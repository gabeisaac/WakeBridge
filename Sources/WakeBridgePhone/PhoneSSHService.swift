import Citadel
import Foundation
import NIO
import NIOSSH

/// Runs the same remote commands as the Mac app, through an SSH library instead of `/usr/bin/ssh`.
final class PhoneSSHService: SSHExecuting, @unchecked Sendable {
    private let hostKeys: HostKeyStore

    init(hostKeys: HostKeyStore) {
        self.hostKeys = hostKeys
    }

    func run(_ command: SSHCommand) async throws -> SSHResult {
        try await perform(command, password: nil)
    }

    func run(_ command: SSHCommand, password: String) async throws -> SSHResult {
        try await perform(command, password: password, remoteInput: nil)
    }

    func run(_ command: SSHCommand, password: String, remoteInput: String) async throws -> SSHResult {
        try await perform(command, password: password, remoteInput: remoteInput)
    }

    private func perform(_ command: SSHCommand, password: String?, remoteInput: String? = nil) async throws -> SSHResult {
        if command.launchPath.hasSuffix("ssh-keygen") {
            guard let index = command.arguments.firstIndex(of: "-R"),
                  command.arguments.indices.contains(index + 1) else {
                return SSHResult(exitCode: 255, stdout: "", stderr: "Could not run ssh\n")
            }
            hostKeys.forget(Self.hostName(command.arguments[index + 1]))
            return SSHResult(exitCode: 0, stdout: "", stderr: "")
        }

        guard let request = Request(command) else {
            return SSHResult(exitCode: 255, stdout: "", stderr: "Could not run ssh\n")
        }

        let authentication: SSHAuthenticationMethod
        if let keyPath = request.keyPath {
            do {
                let pem = try String(contentsOfFile: keyPath, encoding: .utf8)
                let key = try Ed25519OpenSSH.privateKey(fromPEM: pem)
                authentication = .ed25519(username: request.user, privateKey: key)
            } catch {
                return SSHResult(exitCode: 255, stdout: "", stderr: "Identity file \(keyPath) not accessible: no such file or directory.\n")
            }
        } else if let password {
            authentication = .passwordBased(username: request.user, password: password)
        } else {
            return SSHResult(exitCode: 255, stdout: "", stderr: "Permission denied (publickey).\n")
        }

        let gate = HostKeyGate(host: request.host, acceptNew: request.acceptNew, store: hostKeys)
        let client: SSHClient
        do {
            client = try await SSHClient.connect(
                host: request.host,
                port: request.port,
                authenticationMethod: authentication,
                hostKeyValidator: .custom(gate),
                reconnect: .never,
                connectTimeout: .seconds(Int64(request.timeoutSeconds))
            )
        } catch {
            return failure(error)
        }

        let box = OutputBox()
        do {
            let result: SSHResult
            if let remoteInput {
                result = try await execWithInput(client: client, remote: request.remote, remoteInput: remoteInput, box: box)
            } else {
                result = try await read(client.executeCommandStream(request.remote), box: box)
            }
            try? await client.close()
            return result
        } catch let failed as SSHClient.CommandFailed {
            try? await client.close()
            return SSHResult(exitCode: Int32(failed.exitCode), stdout: box.stdout, stderr: box.stderr)
        } catch {
            try? await client.close()
            if box.stdout.isEmpty && box.stderr.isEmpty {
                return failure(error)
            }
            return SSHResult(exitCode: 255, stdout: box.stdout, stderr: box.stderr + "\n" + String(describing: error))
        }
    }

    /// Writes the sudo password to the remote command's stdin. A closed channel is ignored: the command may exit before reading it.
    private func execWithInput(client: SSHClient, remote: String, remoteInput: String, box: OutputBox) async throws -> SSHResult {
        try await client.withExec(remote) { inbound, outbound in
            async let written: Void = Self.writeInput(outbound, remoteInput)
            for try await output in inbound {
                box.append(output)
            }
            _ = await written
        }
        return SSHResult(exitCode: 0, stdout: box.stdout, stderr: box.stderr)
    }

    private static func writeInput(_ outbound: TTYStdinWriter, _ remoteInput: String) async {
        try? await outbound.write(ByteBuffer(string: remoteInput))
    }

    private func read(_ stream: AsyncThrowingStream<ExecCommandOutput, Error>, box: OutputBox) async throws -> SSHResult {
        for try await chunk in stream {
            box.append(chunk)
        }
        return SSHResult(exitCode: 0, stdout: box.stdout, stderr: box.stderr)
    }

    private func failure(_ error: Error) -> SSHResult {
        let text = Self.describe(error)
        if text.contains("REMOTE HOST IDENTIFICATION HAS CHANGED") {
            return SSHResult(exitCode: 255, stdout: "", stderr: "REMOTE HOST IDENTIFICATION HAS CHANGED\n")
        }
        if text.contains("Host key verification failed") || text.contains("InvalidHostKey") {
            return SSHResult(exitCode: 255, stdout: "", stderr: "Host key verification failed\n")
        }
        let lower = text.lowercased()
        if lower.contains("authentication") || lower.contains("permission denied") {
            return SSHResult(exitCode: 255, stdout: "", stderr: "Permission denied (publickey,password).\n")
        }
        if lower.contains("connection refused") {
            return SSHResult(exitCode: 255, stdout: "", stderr: "Connection refused\n")
        }
        if lower.contains("timed out") || lower.contains("timeout") {
            return SSHResult(exitCode: 255, stdout: "", stderr: "Operation timed out\n")
        }
        if lower.contains("resolve") || lower.contains("nodename") || lower.contains("dns") {
            return SSHResult(exitCode: 255, stdout: "", stderr: "Could not resolve hostname\n")
        }
        return SSHResult(exitCode: 255, stdout: "", stderr: text + "\n")
    }

    private static func describe(_ error: Error) -> String {
        var parts = [String(describing: error), error.localizedDescription]
        for child in Mirror(reflecting: error).children {
            if let nested = child.value as? Error {
                parts.append(describe(nested))
            }
        }
        return parts.joined(separator: "\n")
    }

    private static func hostName(_ target: String) -> String {
        guard target.hasPrefix("["), let end = target.firstIndex(of: "]") else { return target }
        return String(target[target.index(after: target.startIndex)..<end])
    }

    private static func text(_ buffer: ByteBuffer) -> String {
        var copy = buffer
        return copy.readString(length: copy.readableBytes) ?? ""
    }

    private final class OutputBox: @unchecked Sendable {
        var stdout = ""
        var stderr = ""

        func append(_ chunk: ExecCommandOutput) {
            switch chunk {
            case .stdout(let buffer):
                stdout += PhoneSSHService.text(buffer)
            case .stderr(let buffer):
                stderr += PhoneSSHService.text(buffer)
            }
        }
    }

    private struct Request {
        var user: String
        var host: String
        var remote: String
        var keyPath: String?
        var acceptNew: Bool
        var port: Int
        var timeoutSeconds: Int

        init?(_ command: SSHCommand) {
            var arguments = command.arguments
            var keyPath: String?
            var acceptNew = false
            var port = 22
            var timeoutSeconds = 8
            var index = 0
            while index < arguments.count {
                let argument = arguments[index]
                if argument == "-o", arguments.indices.contains(index + 1) {
                    let option = arguments[index + 1]
                    if option == "StrictHostKeyChecking=accept-new" {
                        acceptNew = true
                    }
                    if option.hasPrefix("ConnectTimeout="),
                       let value = Int(option.dropFirst("ConnectTimeout=".count)),
                       (3...60).contains(value) {
                        timeoutSeconds = value
                    }
                    index += 2
                    continue
                }
                if argument == "-i", arguments.indices.contains(index + 1) {
                    keyPath = arguments[index + 1]
                    index += 2
                    continue
                }
                if argument == "-p", arguments.indices.contains(index + 1),
                   let value = Int(arguments[index + 1]),
                   (1...65535).contains(value) {
                    port = value
                    index += 2
                    continue
                }
                break
            }
            arguments.removeFirst(index)
            guard arguments.count >= 2 else { return nil }
            let destination = arguments[arguments.count - 2]
            let pieces = destination.split(separator: "@", maxSplits: 1).map(String.init)
            guard pieces.count == 2 else { return nil }
            user = pieces[0]
            host = pieces[1]
            remote = arguments[arguments.count - 1]
            self.keyPath = keyPath
            self.acceptNew = acceptNew
            self.port = port
            self.timeoutSeconds = timeoutSeconds
        }
    }
}

final class HostKeyGate: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    private let host: String
    private let acceptNew: Bool
    private let store: HostKeyStore

    init(host: String, acceptNew: Bool, store: HostKeyStore) {
        self.host = host
        self.acceptNew = acceptNew
        self.store = store
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        switch store.evaluate(host: host, key: hostKey, acceptNew: acceptNew) {
        case .success:
            validationCompletePromise.succeed(())
        case .failure(let error):
            validationCompletePromise.fail(error)
        }
    }
}
