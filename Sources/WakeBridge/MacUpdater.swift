import AppKit
import Darwin
import Foundation
import WakeBridgeCore

enum MacUpdateError: LocalizedError {
    case unreachable
    case noMacDownload
    case needsApplicationsFolder
    case couldNotInstall

    var errorDescription: String? {
        switch self {
        case .unreachable:
            return "Could not check for updates. Try again."
        case .noMacDownload:
            return "The latest release has no Mac download."
        case .needsApplicationsFolder:
            return "Move WakeBridge to the Applications folder, then check again."
        case .couldNotInstall:
            return "The download could not be installed."
        }
    }
}

@MainActor
final class MacUpdater: ObservableObject {
    @Published var status = ""
    @Published private(set) var isBusy = false

    private let session: URLSession
    private let redirectGate: UpdateRedirectGate

    init() {
        let gate = UpdateRedirectGate()
        redirectGate = gate
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        session = URLSession(configuration: configuration, delegate: gate, delegateQueue: nil)
    }

    func check() {
        guard !isBusy else { return }
        isBusy = true
        status = "Checking…"
        Task { await run() }
    }

    private func run() async {
        var willRestart = false
        defer { if !willRestart { isBusy = false } }
        do {
            let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let release = try await fetchRelease()
            guard AppUpdate.isNewer(release.version, than: current) else {
                status = "WakeBridge \(current) is the current version."
                return
            }
            status = "Downloading \(release.version)…"
            let zip = try await download(release.assetURL)
            status = "Installing \(release.version). WakeBridge will restart."
            try await install(zip: zip, expectedVersion: release.version)
            willRestart = true
            AppTermination.quit()
        } catch let error as MacUpdateError {
            status = error.localizedDescription
        } catch let error as AppUpdateError {
            status = error == .noRelease ? MacUpdateError.noMacDownload.localizedDescription : MacUpdateError.unreachable.localizedDescription
        } catch {
            status = MacUpdateError.unreachable.localizedDescription
        }
    }

    private func fetchRelease() async throws -> AppRelease {
        var request = URLRequest(url: AppUpdate.metadataURL)
        request.timeoutInterval = 20
        request.setValue("WakeBridge", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let host = http.url?.host,
              AppUpdate.allowsMetadataHost(host) else {
            throw MacUpdateError.unreachable
        }
        do {
            return try AppUpdate.macRelease(from: data)
        } catch AppUpdateError.noRelease {
            throw MacUpdateError.noMacDownload
        } catch {
            throw MacUpdateError.unreachable
        }
    }

    private func download(_ url: URL) async throws -> URL {
        var request = URLRequest(url: url)
        request.timeoutInterval = 120
        request.setValue("WakeBridge", forHTTPHeaderField: "User-Agent")
        let (file, response) = try await session.download(for: request)
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let host = http.url?.host,
              AppUpdate.allowsDownloadHost(host) else {
            throw MacUpdateError.couldNotInstall
        }
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("WakeBridge-update-\(UUID().uuidString).zip")
        try FileManager.default.moveItem(at: file, to: kept)
        let size = (try? FileManager.default.attributesOfItem(atPath: kept.path)[.size] as? Int) ?? 0
        guard size > 100_000, size < 100_000_000 else { throw MacUpdateError.couldNotInstall }
        return kept
    }

    private func install(zip: URL, expectedVersion: String) async throws {
        let destination = Bundle.main.bundleURL
        if destination.path.contains("/AppTranslocation/") || !FileManager.default.isWritableFile(atPath: destination.deletingLastPathComponent().path) {
            throw MacUpdateError.needsApplicationsFolder
        }
        let app = try await Task.detached {
            try MacUpdater.unpack(zip: zip, expectedVersion: expectedVersion)
        }.value
        let script = """
        #!/bin/sh
        pid="$1"
        source="$2"
        dest="$3"
        i=0
        while /bin/kill -0 "$pid" 2>/dev/null; do
          i=$((i + 1))
          if [ "$i" -gt 300 ]; then
            exit 1
          fi
          /bin/sleep 0.2
        done
        /bin/rm -rf "$dest"
        /usr/bin/ditto "$source" "$dest" || exit 1
        /usr/bin/xattr -dr com.apple.quarantine "$dest" 2>/dev/null || true
        /usr/bin/open "$dest" --args --show-settings
        """
        try UpdateLauncher.spawn(
            script: script,
            arguments: [String(ProcessInfo.processInfo.processIdentifier), app.path, destination.path]
        )
    }

    nonisolated private static func unpack(zip: URL, expectedVersion: String) throws -> URL {
        let unpacked = FileManager.default.temporaryDirectory.appendingPathComponent("WakeBridge-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-xk", zip.path, unpacked.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw MacUpdateError.couldNotInstall }

        let app = unpacked.appendingPathComponent("WakeBridge.app")
        let executable = app.appendingPathComponent("Contents/MacOS/WakeBridge")
        let values = try app.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values.isSymbolicLink != true,
              FileManager.default.fileExists(atPath: executable.path) else {
            throw MacUpdateError.couldNotInstall
        }
        guard let plist = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              plist["CFBundleIdentifier"] as? String == "com.gabeisaac.WakeBridge",
              let found = plist["CFBundleShortVersionString"] as? String,
              AppUpdate.sameVersion(found, expectedVersion) else {
            throw MacUpdateError.couldNotInstall
        }
        return app
    }
}

private enum UpdateLauncher {
    static func spawn(script: String, arguments: [String]) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("WakeBridge-update-\(UUID().uuidString).sh")
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)

        var actions: posix_spawn_file_actions_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw MacUpdateError.couldNotInstall }
        defer { posix_spawn_file_actions_destroy(&actions) }
        let nullFile = open("/dev/null", O_RDWR)
        defer { if nullFile >= 0 { close(nullFile) } }
        if nullFile >= 0 {
            posix_spawn_file_actions_adddup2(&actions, nullFile, STDOUT_FILENO)
            posix_spawn_file_actions_adddup2(&actions, nullFile, STDERR_FILENO)
        }

        var attributes: posix_spawnattr_t?
        guard posix_spawnattr_init(&attributes) == 0 else { throw MacUpdateError.couldNotInstall }
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID))

        let argv = ["/bin/sh", url.path] + arguments
        let owned = argv.map { strdup($0) }
        defer { owned.forEach { free($0) } }
        var cArgs: [UnsafeMutablePointer<CChar>?] = owned.map { UnsafeMutablePointer($0) }
        cArgs.append(nil)

        var pid: pid_t = 0
        let spawned = posix_spawn(&pid, "/bin/sh", &actions, &attributes, &cArgs, environ)
        guard spawned == 0, pid > 0 else { throw MacUpdateError.couldNotInstall }
    }
}

private final class UpdateRedirectGate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let url = request.url,
              url.scheme == "https",
              let host = url.host,
              AppUpdate.allowsMetadataHost(host) || AppUpdate.allowsDownloadHost(host) else {
            return nil
        }
        return request
    }
}
