import AppKit
import Darwin
import Foundation
import SwiftUI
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
    static let shared = MacUpdater()

    @Published var status = ""
    @Published private(set) var isBusy = false
    /// A newer stable Mac release. Nil until a check finds one, and cleared when this copy is current.
    @Published private(set) var offer: AppRelease?
    @Published private(set) var activity: Activity = .idle

    enum Activity: Equatable {
        case idle
        case checking
        case installing
    }

    private let session: URLSession
    private let redirectGate: UpdateRedirectGate
    private var automatic: Task<Void, Never>?
    private var generation = UUID()
    private var lastCheck: Date?
    private var lastSucceeded = false

    private init() {
        let gate = UpdateRedirectGate()
        redirectGate = gate
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        session = URLSession(configuration: configuration, delegate: gate, delegateQueue: nil)
    }

    /// Checks at launch, then again while the app stays open. A success waits a day. A failed check tries again in an hour.
    func startAutomaticChecks() {
        guard automatic == nil else { return }
        automatic = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkIfDue()
                let wait = self?.remainingWait() ?? UpdateCadence.day
                try? await Task.sleep(for: .seconds(max(wait, 60)))
            }
        }
    }

    /// Used when the Mac wakes. The daily wait does not run while the machine is asleep.
    func checkIfDue() async {
        guard automatic != nil else { return }
        guard UpdateCadence.isDue(lastCheck: lastCheck, lastSucceeded: lastSucceeded, now: Date()) else { return }
        await checkQuietly()
    }

    func check() {
        guard activity != .installing else { return }
        let token = UUID()
        generation = token
        isBusy = true
        status = "Checking…"
        Task { await self.perform(token: token, announce: true, installIfNewer: true, pinned: nil) }
    }

    /// Downloads the release the person just confirmed. A quiet check never reaches this.
    func install(_ release: AppRelease) {
        guard activity != .installing else { return }
        let token = UUID()
        generation = token
        isBusy = true
        Task { await self.perform(token: token, announce: true, installIfNewer: true, pinned: release) }
    }

    private func checkQuietly() async {
        guard activity == .idle else { return }
        let token = UUID()
        generation = token
        activity = .checking
        await perform(token: token, announce: false, installIfNewer: false, pinned: nil)
    }

    private func remainingWait() -> TimeInterval {
        guard let lastCheck else { return 0 }
        return UpdateCadence.nextDelay(succeeded: lastSucceeded) - Date().timeIntervalSince(lastCheck)
    }

    private func perform(token: UUID, announce: Bool, installIfNewer: Bool, pinned: AppRelease?) async {
        guard generation == token else { return }
        activity = pinned == nil ? .checking : .installing
        var willRestart = false
        var recorded = false
        defer {
            if generation == token, !willRestart {
                activity = .idle
                if announce { isBusy = false }
            }
        }
        do {
            let release: AppRelease
            if let pinned {
                release = pinned
            } else {
                let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
                let fetched = try await fetchRelease()
                guard generation == token, !Task.isCancelled else { return }
                lastCheck = Date()
                lastSucceeded = true
                recorded = true
                guard AppUpdate.isNewer(fetched.version, than: current) else {
                    offer = nil
                    status = announce ? "WakeBridge \(current) is the current version." : ""
                    return
                }
                offer = fetched
                if !announce {
                    status = ""
                }
                release = fetched
            }
            guard installIfNewer else { return }
            guard generation == token, !Task.isCancelled else { return }
            activity = .installing
            isBusy = true
            status = "Downloading \(release.version)…"
            let zip = try await download(release.assetURL)
            guard generation == token, !Task.isCancelled else { return }
            status = "Installing \(release.version). WakeBridge will restart."
            try await install(zip: zip, expectedVersion: release.version)
            guard generation == token else { return }
            willRestart = true
            AppTermination.quit()
        } catch {
            guard generation == token, !Task.isCancelled else { return }
            if pinned == nil, !recorded {
                lastCheck = Date()
                lastSucceeded = false
            }
            if announce {
                status = Self.message(for: error)
            }
        }
    }

    private static func message(for error: Error) -> String {
        if let error = error as? MacUpdateError {
            return error.localizedDescription
        }
        if let error = error as? AppUpdateError, error == .noRelease {
            return MacUpdateError.noMacDownload.localizedDescription
        }
        return MacUpdateError.unreachable.localizedDescription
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

enum UpdateButtonPlacement {
    /// White capsule on the gradient title bar.
    case titlebar
    /// Compact button at the top of the menu.
    case menu
}

struct UpdateOfferButton: View {
    var placement: UpdateButtonPlacement
    @ObservedObject private var updater = MacUpdater.shared

    var body: some View {
        if let offer = updater.offer {
            VStack(alignment: placement == .menu ? .leading : .trailing, spacing: 2) {
                button(for: offer)
                    .disabled(updater.activity == .installing)
                    .help("Downloads WakeBridge \(offer.version), installs it, and restarts.")
                    .accessibilityLabel(title(for: offer))
                if placement == .menu, showsFailure {
                    Text(updater.status)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder
    private func button(for offer: AppRelease) -> some View {
        if placement == .titlebar {
            Button(action: UpdatePrompt.confirmAndInstall) {
                Text(title(for: offer))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .foregroundStyle(Color(red: 95.0 / 255, green: 63.0 / 255, blue: 120.0 / 255))
                    .background(Capsule().fill(Color.white.opacity(updater.activity == .installing ? 0.55 : 0.92)))
            }
            .buttonStyle(.plain)
        } else {
            Button(title(for: offer), action: UpdatePrompt.confirmAndInstall)
                .controlSize(.small)
        }
    }

    private func title(for offer: AppRelease) -> String {
        updater.activity == .installing ? "Installing…" : "Update to \(offer.version)"
    }

    private var showsFailure: Bool {
        updater.activity == .idle && !updater.status.isEmpty
    }
}

@MainActor
enum UpdatePrompt {
    private static var isPresented = false

    static func confirmAndInstall() {
        guard !isPresented, MacUpdater.shared.activity != .installing, let release = MacUpdater.shared.offer else { return }
        isPresented = true
        let waking = AppRuntime.model.phases.values.contains { $0.isWorking }
        StatusItemController.shared.hideMenu()
        Task { @MainActor in
            defer { isPresented = false }
            let alert = NSAlert()
            alert.messageText = "Install WakeBridge \(release.version)?"
            alert.informativeText = waking
                ? "WakeBridge downloads it, installs it, and restarts. A wake that is still waiting will stop. A packet that already left may still turn the computer on."
                : "WakeBridge downloads it, installs it, and restarts."
            alert.addButton(withTitle: "Install")
            alert.addButton(withTitle: "Cancel")
            alert.alertStyle = .informational
            alert.window.appearance = AppRuntime.model.settings.appearance.nsAppearance
            alert.window.level = .statusBar
            NSApp.activateIgnoringOthers()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            MacUpdater.shared.install(release)
        }
    }
}
