import Foundation

public struct SSHResult: Equatable, Sendable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public protocol SSHExecuting: Sendable {
    func run(_ command: SSHCommand) async throws -> SSHResult
    /// `password` is used only for this process, through SSH_ASKPASS. It is not an argument.
    func run(_ command: SSHCommand, password: String) async throws -> SSHResult
    /// `password` is still SSH_ASKPASS only. `remoteInput` is the remote command's stdin, used for `sudo -S`.
    func run(_ command: SSHCommand, password: String, remoteInput: String) async throws -> SSHResult
}

public enum SSHFailureFormatting {
    public static let bridgeUnreachable = "Bridge unreachable"
    public static let permissionDenied = "SSH permission denied"
    public static let connectionRefused = "SSH connection refused"
    public static let couldNotResolve = "Could not resolve the bridge"
    public static let unknownHostKey = "WakeBridge has not trusted this bridge yet."
    public static let hostKeyChanged = "The bridge's identity changed. Trust it again only if you expected that."
    public static let keyNotFound = "SSH key not found"
    public static let keyPermissions = "SSH key permissions are too open"
    public static let networkUnreachable = "Bridge cannot reach that network"

    public static func message(for result: SSHResult, missingCommand: String? = nil) -> String {
        let combined = result.stderr + "\n" + result.stdout
        let lower = combined.lowercased()

        if let missingCommand {
            if result.exitCode == 127 || lower.contains("command not found") {
                return "\(missingCommand) is not installed on the bridge"
            }
        }
        if lower.contains("remote host identification has changed")
            || (lower.contains("host key") && lower.contains("has changed")) {
            return hostKeyChanged
        }
        if lower.contains("host key verification failed")
            || lower.contains("host key is not known")
            || lower.contains("no matching host key") {
            return unknownHostKey
        }
        if lower.contains("permission denied") {
            return permissionDenied
        }
        if lower.contains("connection refused") {
            return connectionRefused
        }
        if lower.contains("could not resolve")
            || lower.contains("nodename nor servname")
            || lower.contains("name or service not known")
            || lower.contains("temporary failure in name resolution") {
            return couldNotResolve
        }
        if lower.contains("no route to host") || lower.contains("timed out") || lower.contains("operation timed out") {
            return bridgeUnreachable
        }
        if lower.contains("network is unreachable") {
            return networkUnreachable
        }
        if lower.contains("identity file") && (lower.contains("not accessible") || lower.contains("no such file")) {
            return keyNotFound
        }
        if lower.contains("unprotected private key") || lower.contains("bad permissions") {
            return keyPermissions
        }

        let line = result.stderr
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
        if line.isEmpty {
            return "SSH failed (\(result.exitCode))"
        }
        let cleaned = line.hasPrefix("ssh: ") ? String(line.dropFirst(5)) : line
        if cleaned.count > 96 {
            return String(cleaned.prefix(95)) + "…"
        }
        return cleaned
    }

    /// Appends a short raw SSH excerpt when the user asked to see connection detail.
    public static func withDetail(_ message: String, result: SSHResult, enabled: Bool) -> String {
        guard enabled else { return message }
        let raw = [result.stderr, result.stdout]
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return message }
        let clipped = raw.count > 240 ? String(raw.prefix(239)) + "…" : raw
        return message + "\n" + clipped
    }
}

/// Runs `/usr/bin/ssh` with `Process`. The environment is inherited so the
/// existing agent, `~/.ssh/config`, and Tailscale DNS keep working.
#if os(macOS)
public final class ProcessSSHService: SSHExecuting, @unchecked Sendable {
    public init() {}

    public func run(_ command: SSHCommand) async throws -> SSHResult {
        try await execute(command, password: nil, remoteInput: nil)
    }

    public func run(_ command: SSHCommand, password: String) async throws -> SSHResult {
        try await execute(command, password: password, remoteInput: nil)
    }

    public func run(_ command: SSHCommand, password: String, remoteInput: String) async throws -> SSHResult {
        try await execute(command, password: password, remoteInput: remoteInput)
    }

    private func execute(_ command: SSHCommand, password: String?, remoteInput: String?) async throws -> SSHResult {
        let askPass = try password.map(AskPassFiles.init)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.launchPath)
        process.arguments = command.arguments
        let inputPipe = Pipe()
        process.standardInput = remoteInput == nil ? FileHandle.nullDevice : inputPipe
        process.qualityOfService = .userInitiated
        askPass?.apply(to: process)

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        try process.run()
        if let remoteInput {
            let writer = inputPipe.fileHandleForWriting
            writer.write(Data(remoteInput.utf8))
            try? writer.close()
        }
        if Task.isCancelled, process.isRunning {
            process.terminate()
        }

        return await withTaskCancellationHandler { [askPass] in
            withExtendedLifetime(askPass) {}
            return await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let group = DispatchGroup()
                    var outputData = Data()
                    var errorData = Data()

                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }

                    process.waitUntilExit()
                    group.wait()

                    let result = SSHResult(
                        exitCode: process.terminationStatus,
                        stdout: String(decoding: outputData, as: UTF8.self),
                        stderr: String(decoding: errorData, as: UTF8.self)
                    )
                    continuation.resume(returning: result)
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }
}

/// Holds the one-time password where `ssh` can read it via `SSH_ASKPASS`, not on the command line.
private final class AskPassFiles {
    private let directory: URL
    private let program: URL

    init(password: String) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WakeBridge-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let secret = directory.appendingPathComponent("secret")
        program = directory.appendingPathComponent("askpass")
        do {
            try Data((password + "\n").utf8).write(to: secret, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: secret.path)
            let script = "#!/bin/sh\n/bin/cat '\(secret.path)'\n"
            try Data(script.utf8).write(to: program, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: program.path)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func apply(to process: Process) {
        var environment = ProcessInfo.processInfo.environment
        environment["SSH_ASKPASS"] = program.path
        environment["SSH_ASKPASS_REQUIRE"] = "force"
        if environment["DISPLAY"] == nil {
            environment["DISPLAY"] = "1"
        }
        process.environment = environment
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }
}
#endif
