import Combine
import CryptoKit
import Foundation
import SwiftUI
import UIKit
import UserNotifications

struct PhoneOpenOffer: Identifiable, Equatable {
    var id: UUID
    var url: URL
}

enum PhoneConnection: Equatable {
    case idle
    case running
    case success(String)
    case failure(String)
}

@MainActor
final class PhoneModel: ObservableObject {
    @Published private(set) var devices: [Device]
    @Published private(set) var settings: BridgeSettings
    /// The appearance currently drawn. System is resolved to Light or Dark so it can replace the previous choice.
    @Published var interfaceScheme: ColorScheme = .light
    @Published private(set) var phases: [UUID: DevicePhase]
    @Published var section = 0
    @Published var connection: PhoneConnection = .idle
    @Published var saveError: String?
    @Published var pendingWakeAll = false
    @Published var openOffer: PhoneOpenOffer?
    @Published var transferMessage: String?

    private let store: Store
    private let engine: WakeEngine
    private var operations: [UUID: Operation] = [:]
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    private struct Operation {
        var generation: UUID
        var kind: Kind
        var task: Task<Void, Never>
    }

    private enum Kind {
        case wake
        case refresh
    }

    init() {
        let store = Store()
        let directory = store.fileURL.deletingLastPathComponent()
        self.store = store
        engine = WakeEngine(ssh: PhoneSSHService(hostKeys: HostKeyStore(directory: directory)))
        let state = store.load()
        devices = state.devices
        settings = state.settings
        interfaceScheme = state.settings.appearance.resolvedColorScheme
        phases = Dictionary(uniqueKeysWithValues: state.devices.map { ($0.id, DevicePhase.unknown) })
    }

    func refreshSystemAppearance() {
        guard settings.appearance == .system else { return }
        interfaceScheme = AppAppearance.system.resolvedColorScheme
    }

    func phase(for id: UUID) -> DevicePhase {
        phases[id] ?? .unknown
    }

    var bridgeAddress: String {
        let user = Validation.trimmed(settings.sshUser)
        let host = Validation.trimmed(settings.host)
        if user.isEmpty && host.isEmpty { return "Bridge not set" }
        return "\(user)@\(host)"
    }

    /// A successful check this session, or a key already saved for this bridge.
    var bridgeIsConnected: Bool {
        switch connection {
        case .failure, .running:
            return false
        case .success:
            return true
        case .idle:
            return settings.hasSavedLogin
        }
    }

    var favoriteDevice: Device? {
        WakeSelection.favorite(in: devices, id: settings.favoriteDeviceID)
    }

    var wakeAllTargets: [Device] {
        WakeSelection.wakeAllTargets(in: devices)
    }

    func wake(_ device: Device) {
        begin(.wake, device: device)
    }

    func stop(_ id: UUID) {
        operations[id]?.task.cancel()
        operations[id] = nil
        phases[id] = .stopped
    }

    func setFavorite(_ id: UUID) {
        settings.favoriteDeviceID = id
        persist()
    }

    func wakeAll() {
        let targets = wakeAllTargets
        guard !targets.isEmpty else { return }
        if WakeSelection.shouldConfirmWakeAll(enabled: settings.confirmWakeAll, targets: targets) {
            pendingWakeAll = true
            return
        }
        performWakeAll()
    }

    func performWakeAll() {
        for device in wakeAllTargets {
            wake(device)
        }
    }

    func refreshQuietly() {
        for device in devices where !phase(for: device.id).isWorking {
            begin(.refresh, device: device)
        }
    }

    func addDevice(_ device: Device) {
        devices.append(device)
        phases[device.id] = .unknown
        persist()
    }

    func updateDevice(_ device: Device) {
        guard let index = devices.firstIndex(where: { $0.id == device.id }) else { return }
        devices[index] = device
        persist()
    }

    func removeDevice(_ id: UUID) {
        operations[id]?.task.cancel()
        operations[id] = nil
        devices.removeAll { $0.id == id }
        phases[id] = nil
        if settings.favoriteDeviceID == id {
            settings.favoriteDeviceID = nil
        }
        if openOffer?.id == id { openOffer = nil }
        persist()
    }

    func updateSettings(_ body: (inout BridgeSettings) -> Void) {
        var copy = settings
        body(&copy)
        settings = copy
        connection = .idle
        persist()
    }

    func updatePreferences(_ body: (inout BridgeSettings) -> Void) {
        var copy = settings
        body(&copy)
        settings = copy
        persist()
        interfaceScheme = settings.appearance.resolvedColorScheme
    }

    func exportFile() throws -> URL {
        let data = try PortableTransfer.data(devices: devices, settings: settings)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("WakeBridge.json")
        try data.write(to: url, options: .atomic)
        return url
    }

    func importPortable(_ data: Data, mode: ImportMode) {
        do {
            let copy = try PortableTransfer.load(data)
            let next = PortableTransfer.apply(
                copy,
                to: PersistedState(devices: devices, settings: settings),
                mode: mode
            )
            devices = next.devices
            settings = next.settings
            var kept: [UUID: DevicePhase] = [:]
            for device in devices {
                kept[device.id] = phases[device.id] ?? .unknown
            }
            phases = kept
            connection = .idle
            transferMessage = "Imported. Connect once if this iPhone does not have the login key yet."
            persist()
        } catch let error as PortableCopyError {
            transferMessage = error.description
        } catch {
            transferMessage = PortableCopyError.unreadable.description
        }
    }

    func openOffered() {
        guard let offer = openOffer else { return }
        UIApplication.shared.open(offer.url)
    }

    func connect(password: String) {
        if password.isEmpty {
            testConnection()
        } else {
            installKey(password: password)
        }
    }

    func forgetBridgeLogin() {
        let path = Validation.trimmed(settings.sshKeyPath)
        guard !path.isEmpty else { return }
        guard let message = Validation.settingsMessage(settings) else {
            connection = .running
            let settings = settings
            let directory = store.fileURL.deletingLastPathComponent()
            Task { [weak self] in
                guard let self else { return }
                guard let line = self.publicKeyLine(at: path) else {
                    self.connection = .failure("Couldn't read the SSH key, so the bridge login was left in place.")
                    return
                }
                let report = await self.engine.removeLoginKey(settings: settings, publicKeyLine: line)
                guard report.succeeded else {
                    self.connection = .failure(self.wording(report.message))
                    return
                }
                if InstalledKey.isManaged(path: path, in: directory) {
                    InstalledKey.removeManagedFiles(atPrivateKeyPath: path)
                }
                self.updatePreferences { $0.sshKeyPath = "" }
                self.connection = .success(self.wording(report.message))
            }
            return
        }
        connection = .failure(message)
    }

    func trust(replaceExisting: Bool) {
        guard let message = Validation.settingsMessage(settings) else {
            connection = .running
            let settings = settings
            Task { [weak self] in
                let report = await self?.engine.trustHost(settings: settings, replaceExisting: replaceExisting)
                guard let self, let report else { return }
                self.connection = report.succeeded ? .success(self.wording(report.message)) : .failure(self.wording(report.message))
                if report.succeeded { self.refreshQuietly() }
            }
            return
        }
        connection = .failure(message)
    }

    private func testConnection() {
        guard let message = Validation.settingsMessage(settings) else {
            connection = .running
            let settings = settings
            Task { [weak self] in
                let report = await self?.engine.testConnection(settings: settings)
                guard let self, let report else { return }
                self.connection = report.succeeded ? .success(self.wording(report.message)) : .failure(self.wording(report.message))
            }
            return
        }
        connection = .failure(message)
    }

    private func installKey(password: String) {
        guard let message = Validation.settingsMessage(settings) else {
            connection = .running
            let settings = settings
            Task { [weak self] in
                guard let self else { return }
                let pair: (privateKeyPath: String, publicKeyLine: String)
                do {
                    pair = try self.loadOrCreateKey()
                } catch let error as KeyLoginError {
                    self.connection = .failure(error.description)
                    return
                } catch {
                    self.connection = .failure(KeyLoginError.couldNotCreateKey.description)
                    return
                }
                let report = await self.engine.installKeyLogin(
                    settings: settings,
                    privateKeyPath: pair.privateKeyPath,
                    publicKeyLine: pair.publicKeyLine,
                    password: password
                )
                if let path = report.installedKeyPath {
                    self.updateSettings { $0.sshKeyPath = path }
                }
                self.connection = report.succeeded ? .success(self.wording(report.message)) : .failure(self.wording(report.message))
                if report.succeeded { self.refreshQuietly() }
            }
            return
        }
        connection = .failure(message)
    }

    private func publicKeyLine(at path: String) -> String? {
        if let line = InstalledKey.publicKeyLine(besidePrivateKey: path) {
            return line
        }
        guard let pem = try? String(contentsOfFile: path, encoding: .utf8),
              let key = try? Ed25519OpenSSH.privateKey(fromPEM: pem) else {
            return nil
        }
        let line = Ed25519OpenSSH.publicKeyLine(key)
        return KeyMaterial.isInstallablePublicKey(line) ? line : nil
    }

    private func loadOrCreateKey() throws -> (privateKeyPath: String, publicKeyLine: String) {
        let directory = store.fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let privateURL = directory.appendingPathComponent(ManagedKey.fileName)
        let publicURL = privateURL.appendingPathExtension("pub")
        let key: Curve25519.Signing.PrivateKey
        if FileManager.default.fileExists(atPath: privateURL.path) {
            key = try Ed25519OpenSSH.privateKey(fromPEM: String(contentsOf: privateURL, encoding: .utf8))
        } else {
            key = Curve25519.Signing.PrivateKey()
            try Data(Ed25519OpenSSH.privateKeyPEM(key).utf8).write(to: privateURL, options: .atomic)
        }
        let line = Ed25519OpenSSH.publicKeyLine(key)
        guard KeyMaterial.isInstallablePublicKey(line) else { throw KeyLoginError.couldNotReadKey }
        try Data((line + "\n").utf8).write(to: publicURL, options: .atomic)
        return (privateURL.path, line)
    }

    private func begin(_ kind: Kind, device: Device) {
        operations[device.id]?.task.cancel()
        let generation = UUID()
        if kind == .wake {
            phases[device.id] = .working(WakeCopy.checking)
        }
        holdBackground()
        let settings = settings
        let task = Task { [weak self] in
            guard let self else { return }
            switch kind {
            case .wake:
                await self.engine.wake(device: device, settings: settings) { phase in
                    await self.record(phase, for: device.id, generation: generation)
                } onBroadcast: { broadcast in
                    await self.recordBroadcast(broadcast, for: device.id, generation: generation)
                }
            case .refresh:
                let phase = await self.engine.refresh(device: device, settings: settings)
                self.record(phase, for: device.id, generation: generation)
            }
            self.finish(device.id, generation: generation)
        }
        operations[device.id] = Operation(generation: generation, kind: kind, task: task)
    }

    private func record(_ phase: DevicePhase, for id: UUID, generation: UUID) {
        guard let operation = operations[id], operation.generation == generation else { return }
        guard let device = devices.first(where: { $0.id == id }) else { return }
        phases[id] = phase
        guard operation.kind == .wake else { return }
        if phase.isOnline || phase.isFailed, WakeSelection.shouldNotify(phase, settings: settings) {
            PhoneNotifier.announce(name: device.name, phase: phase)
        }
        if phase.isOnline, !phase.detail.hasPrefix("Already online"), let url = OpenLink.url(device.openWhenOnline) {
            openOffer = PhoneOpenOffer(id: device.id, url: url)
        }
    }

    private func recordBroadcast(_ broadcast: String, for id: UUID, generation: UUID) {
        guard operations[id]?.generation == generation else { return }
        guard var device = devices.first(where: { $0.id == id }), !device.lockBroadcast else { return }
        device.broadcastAddress = broadcast
        updateDevice(device)
    }

    private func finish(_ id: UUID, generation: UUID) {
        guard operations[id]?.generation == generation else { return }
        operations[id] = nil
        if operations.isEmpty { endBackground() }
    }

    private func persist() {
        do {
            try store.save(PersistedState(devices: devices, settings: settings))
            saveError = nil
        } catch {
            saveError = "Couldn't save. \(error.localizedDescription)"
        }
    }

    private func wording(_ message: String) -> String {
        message.replacingOccurrences(of: "This Mac has not trusted", with: "This iPhone has not trusted")
    }

    private func holdBackground() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            Task { @MainActor in self?.endBackground() }
        }
    }

    private func endBackground() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

enum PhoneNotifier {
    static func prepare() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func announce(name: String, phase: DevicePhase) {
        let content = UNMutableNotificationContent()
        content.title = name
        content.body = phase.detail
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
