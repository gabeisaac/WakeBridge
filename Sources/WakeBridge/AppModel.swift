import AppKit
import Combine
import Foundation
import SwiftUI
import WakeBridgeCore

enum ConnectionTestState: Equatable {
    case idle
    case running
    case success(String)
    case failure(String)
}

enum HostKeyIssue: Equatable {
    case unknown
    case changed
}

enum AppSection: String {
    case devices
    case settings
}

private extension AppModel {
    var connectionFailureMessage: String? {
        if case .failure(let message) = connectionTest {
            return message
        }
        return nil
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var devices: [Device]
    @Published private(set) var bridges: [Bridge]
    @Published private(set) var settings: BridgeSettings
    @Published var bridgeToEdit: UUID?
    /// The appearance currently drawn. System is resolved to Light or Dark so it can replace the previous choice.
    @Published var interfaceScheme: ColorScheme = .light
    @Published private(set) var phases: [UUID: DevicePhase]
    @Published var section: AppSection = .devices
    @Published var connectionTest: ConnectionTestState = .idle
    @Published var loginItemMessage: String?
    @Published var saveError: String?

    private let store: Store
    private let engine: WakeEngine
    private var operations: [UUID: Operation] = [:]
    private var menuRefreshTask: Task<Void, Never>?
    private var menuIsOpen = false
    private var lastWakeLink: (target: String, at: Date)?

    private struct Operation {
        var generation: UUID
        var kind: Kind
        var task: Task<Void, Never>
    }

    private enum Kind {
        case wake
        case refresh
    }

    init(store: Store = Store(), engine: WakeEngine = WakeEngine(ssh: ProcessSSHService())) {
        self.store = store
        self.engine = engine
        let state = store.load()
        devices = state.devices
        bridges = state.bridges
        settings = state.settings
        interfaceScheme = state.settings.appearance.resolvedColorScheme
        phases = Dictionary(uniqueKeysWithValues: state.devices.map { ($0.id, DevicePhase.unknown) })
    }

    var isRefreshing: Bool {
        devices.contains { phase(for: $0.id).isWorking && operations[$0.id]?.kind == .refresh }
    }

    var isWaking: Bool {
        devices.contains { phase(for: $0.id).isWorking && operations[$0.id]?.kind == .wake }
    }

    func scanNetwork(bridgeID: UUID?) async -> NetworkScanResult {
        let ssh: BridgeSettings
        if let id = bridgeID, let bridge = bridges.first(where: { $0.id == id }) {
            ssh = BridgeList.sshSettings(for: bridge, preferences: settings)
        } else if bridgeID == nil, let bridge = bridges.first {
            ssh = BridgeList.sshSettings(for: bridge, preferences: settings)
        } else if !Validation.trimmed(settings.host).isEmpty {
            ssh = settings
        } else {
            return NetworkScanResult(devices: [], summary: "", message: "Set the bridge in Settings, then try again.")
        }
        return await engine.discover(settings: ssh)
    }

    func addDiscovered(_ found: [DiscoveredDevice], bridgeID: UUID?) {
        let saved = Set(devices.compactMap { Validation.normalizedMAC($0.macAddress) })
        for item in found {
            guard !saved.contains(item.macAddress) else { continue }
            addDevice(Device(
                name: item.ipAddress,
                macAddress: item.macAddress,
                ipAddress: item.ipAddress,
                broadcastAddress: item.broadcastAddress,
                bridgeID: bridgeID
            ))
        }
    }

    var menuBarStatus: MenuBarStatus {
        if devices.contains(where: { phase(for: $0.id).isWorking }) {
            return .working
        }
        if MenuBarAttention.showsFailure(
            enabled: settings.showOfflineInMenuBar,
            anyComputerFailed: devices.contains(where: { phase(for: $0.id).isFailed })
        ) {
            return .failed
        }
        return .idle
    }

    var bridgeAddress: String {
        let user = Validation.trimmed(settings.sshUser)
        let host = Validation.trimmed(settings.host)
        if user.isEmpty && host.isEmpty { return "Bridge not set" }
        return "\(user)@\(host)"
    }

    var bridgeSettingsAreValid: Bool {
        Validation.settingsMessage(settings) == nil
    }

    /// A successful check this session, or a key already saved for this bridge.
    var bridgeIsConnected: Bool {
        switch connectionTest {
        case .failure, .running:
            return false
        case .success:
            return true
        case .idle:
            return settings.hasSavedLogin
        }
    }

    func phase(for id: UUID) -> DevicePhase {
        phases[id] ?? .unknown
    }

    var favoriteDevice: Device? {
        WakeSelection.favorite(in: devices, id: settings.favoriteDeviceID)
    }

    var wakeAllTargets: [Device] {
        WakeSelection.wakeAllTargets(in: devices)
    }

    var shortcutLabel: String {
        guard settings.hotKeyEnabled else { return "Shortcut off" }
        return HotKeyLabel.describe(code: settings.hotKeyCode, modifiers: settings.hotKeyModifiers)
    }

    var statusToolTip: String {
        let shortcut = settings.hotKeyEnabled ? " \(shortcutLabel) wakes the favorite from anywhere." : ""
        guard let favorite = favoriteDevice else { return "Click for the menu." }
        if settings.rightClickWakesAll, devices.count > 1 {
            return "Click for the menu. Right-click to wake every included computer.\(shortcut)"
        }
        return "Click for the menu. Right-click to wake \(favorite.name).\(shortcut)"
    }

    var menuHint: String {
        guard let favorite = favoriteDevice else {
            return "Set the bridge in Settings, then add a computer."
        }
        let shortcut = settings.hotKeyEnabled ? " \(shortcutLabel) wakes \(favorite.name)." : ""
        if settings.rightClickWakesAll, devices.count > 1 {
            return "Right-click to wake every included computer.\(shortcut)"
        }
        return "Right-click to wake \(favorite.name).\(shortcut)"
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

    /// Wakes the favorite, or the first computer when none is starred.
    func wakeFavorite() {
        guard let favoriteDevice else { return }
        wake(favoriteDevice)
    }

    func open(url: URL) {
        guard let target = WakeLink.target(in: url) else { return }
        if let last = lastWakeLink, last.target == target, Date().timeIntervalSince(last.at) < 1 {
            return
        }
        lastWakeLink = (target, Date())
        if let id = UUID(uuidString: target), let device = devices.first(where: { $0.id == id }) {
            wake(device)
            return
        }
        if let device = devices.first(where: {
            $0.name.compare(target, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) {
            wake(device)
        }
    }

    func wakeAll() {
        let targets = wakeAllTargets
        guard !targets.isEmpty else { return }
        if WakeSelection.shouldConfirmWakeAll(enabled: settings.confirmWakeAll, targets: targets) {
            StatusItemController.shared.hideMenu()
            let pending = targets
            Task { @MainActor in
                self.confirmWakeAll(pending)
            }
            return
        }
        for device in targets { wake(device) }
    }

    func wakeFromRightClick() {
        if settings.rightClickWakesAll {
            wakeAll()
            return
        }
        wakeFavorite()
    }

    private func confirmWakeAll(_ targets: [Device]) {
        let alert = NSAlert()
        alert.messageText = WakeSelection.wakeAllConfirmationTitle(for: targets)
        alert.informativeText = WakeSelection.wakeAllConfirmationDetail(for: targets)
        alert.addButton(withTitle: "Wake")
        alert.addButton(withTitle: "Cancel")
        alert.window.appearance = settings.appearance.nsAppearance
        alert.window.level = .statusBar
        NSApp.activateIgnoringOthers()
        if alert.runModal() == .alertFirstButtonReturn {
            for device in targets { wake(device) }
        }
    }

    func refreshAllQuietly() {
        for device in devices where !phase(for: device.id).isWorking {
            begin(.refresh, device: device)
        }
    }

    func menuDidOpen() {
        menuIsOpen = true
        guard settings.refreshOnMenuOpen else { return }
        refreshAllQuietly()
        startMenuRefreshLoop()
    }

    func menuDidClose() {
        menuIsOpen = false
        menuRefreshTask?.cancel()
        menuRefreshTask = nil
    }

    func macWillSleep() {
        menuRefreshTask?.cancel()
        menuRefreshTask = nil
        for operation in operations.values {
            operation.task.cancel()
        }
        operations.removeAll()
        markAllUnknown()
    }

    func macDidWake() {
        markAllUnknown()
        refreshAllQuietly()
        if menuIsOpen, settings.refreshOnMenuOpen {
            startMenuRefreshLoop()
        }
    }

    func addDevice(_ device: Device) {
        var device = device
        if bridges.count <= 1 {
            bridges = BridgeList.reconcile(bridges: bridges, settings: settings)
        }
        if device.bridgeID == nil {
            device.bridgeID = bridges.first?.id
        }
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
        persist()
    }

    func moveDevices(from source: IndexSet, to destination: Int) {
        devices.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func updateSettings(_ body: (inout BridgeSettings) -> Void) {
        var copy = settings
        body(&copy)
        let dockChanged = copy.showDockIcon != settings.showDockIcon
        settings = copy
        connectionTest = .idle
        if dockChanged {
            WindowPresenter.shared.refreshDock()
        }
        persist()
    }

    /// Saves a preference without clearing the connection result.
    func updatePreferences(_ body: (inout BridgeSettings) -> Void) {
        var copy = settings
        body(&copy)
        let hotKeyChanged = copy.hotKeyEnabled != settings.hotKeyEnabled
            || copy.hotKeyCode != settings.hotKeyCode
            || copy.hotKeyModifiers != settings.hotKeyModifiers
        let appearanceChanged = copy.appearance != settings.appearance
        settings = copy
        persist()
        if hotKeyChanged {
            StatusItemController.shared.applyHotKey()
        }
        if appearanceChanged {
            AppearanceController.apply(settings.appearance)
        }
    }

    func exportData() throws -> Data {
        try PortableTransfer.data(devices: devices, settings: settings, bridges: bridges)
    }

    func bridge(for device: Device) -> Bridge? {
        BridgeList.bridge(for: device, in: bridges)
    }

    func bridgeStatus(_ bridge: Bridge) -> String {
        let details = devices.filter { $0.bridgeID == bridge.id }.map { phase(for: $0.id).detail }
        return BridgeList.status(of: bridge, details: details)
    }

    func computers(on bridgeID: UUID) -> Int {
        devices.filter { $0.bridgeID == bridgeID }.count
    }

    @discardableResult
    func prepareNewBridge() -> UUID {
        if bridges.count <= 1 {
            bridges = BridgeList.reconcile(bridges: bridges, settings: settings)
        }
        let bridge = Bridge()
        bridges.append(bridge)
        persist()
        return bridge.id
    }

    func updateBridge(_ bridge: Bridge) {
        if BridgeList.isDuplicate(bridge, in: bridges) {
            saveError = "A bridge with that host, user, and port is already in the list."
            return
        }
        if let index = bridges.firstIndex(where: { $0.id == bridge.id }) {
            bridges[index] = bridge
        } else {
            bridges.append(bridge)
        }
        saveError = nil
        persist()
    }

    func moveBridges(from source: IndexSet, to destination: Int) {
        bridges.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func removeBridge(_ id: UUID) {
        let path = bridges.first { $0.id == id }?.sshKeyPath ?? ""
        let directory = store.fileURL.deletingLastPathComponent()
        devices.removeAll { $0.bridgeID == id }
        phases = phases.filter { deviceID, _ in devices.contains { $0.id == deviceID } }
        bridges.removeAll { $0.id == id }
        if settings.favoriteDeviceID.map({ favorite in !devices.contains(where: { $0.id == favorite }) }) == true {
            settings.favoriteDeviceID = nil
        }
        if InstalledKey.isManaged(path: path, in: directory) {
            InstalledKey.removeManagedFiles(atPrivateKeyPath: path)
        }
        if bridges.isEmpty {
            settings.host = ""
            settings.sshUser = ""
            settings.sshKeyPath = ""
        }
        if bridgeToEdit == id { bridgeToEdit = nil }
        persist()
    }

    func connectBridge(_ bridge: Bridge, password: String) {
        let fileName = BridgeList.managedFileName(for: bridge, primaryID: bridges.first?.id)
        runBridgeLogin(bridge, fileName: fileName, password: password)
    }

    func importPortable(_ data: Data, mode: ImportMode) throws {
        let copy = try PortableTransfer.load(data)
        let next = PortableTransfer.apply(
            copy,
            to: PersistedState(devices: devices, settings: settings, bridges: bridges),
            mode: mode
        )
        devices = next.devices
        bridges = next.bridges
        settings = next.settings
        var kept: [UUID: DevicePhase] = [:]
        for device in devices {
            kept[device.id] = phases[device.id] ?? .unknown
        }
        phases = kept
        connectionTest = .idle
        persist()
    }

    func setShowDockIcon(_ show: Bool) {
        guard settings.showDockIcon != show else { return }
        settings.showDockIcon = show
        WindowPresenter.shared.refreshDock()
        persist()
    }

    func setRefreshOnMenuOpen(_ enabled: Bool) {
        guard settings.refreshOnMenuOpen != enabled else { return }
        settings.refreshOnMenuOpen = enabled
        if enabled, menuIsOpen {
            refreshAllQuietly()
            startMenuRefreshLoop()
        } else if !enabled {
            menuRefreshTask?.cancel()
            menuRefreshTask = nil
        }
        persist()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemController.setEnabled(enabled)
            settings.launchAtLogin = LoginItemController.isEnabled
            loginItemMessage = LoginItemController.statusMessage
            saveError = nil
        } catch {
            settings.launchAtLogin = LoginItemController.isEnabled
            loginItemMessage = "Couldn't change the login item. \(error.localizedDescription)"
        }
        persist()
    }

    func refreshLoginItemStatus() {
        let enabled = LoginItemController.isEnabled
        loginItemMessage = LoginItemController.statusMessage
        guard settings.launchAtLogin != enabled else { return }
        settings.launchAtLogin = enabled
        persist()
    }

    var hostKeyIssue: HostKeyIssue? {
        let messages = devices.map { phase(for: $0.id).detail } + [connectionFailureMessage].compactMap { $0 }
        if messages.contains(SSHFailureFormatting.hostKeyChanged) {
            return .changed
        }
        if messages.contains(SSHFailureFormatting.unknownHostKey) {
            return .unknown
        }
        return nil
    }

    func trustBridge(replaceExisting: Bool) {
        guard bridgeSettingsAreValid else {
            connectionTest = .failure(Validation.settingsMessage(settings) ?? InputError.host.description)
            return
        }
        connectionTest = .running
        let settings = settings
        Task { [weak self] in
            let report = await self?.engine.trustHost(settings: settings, replaceExisting: replaceExisting)
            guard let self, let report else { return }
            self.connectionTest = report.succeeded ? .success(report.message) : .failure(report.message)
            if report.succeeded {
                self.refreshAllQuietly()
            }
        }
    }

    func installKeyLogin(password: String) {
        guard bridgeSettingsAreValid else {
            connectionTest = .failure(Validation.settingsMessage(settings) ?? InputError.host.description)
            return
        }
        connectionTest = .running
        let settings = settings
        let directory = store.fileURL.deletingLastPathComponent()
        Task { [weak self] in
            let pair: (privateKeyPath: String, publicKeyLine: String)
            do {
                pair = try ManagedKey.loadOrCreate(in: directory)
            } catch let error as KeyLoginError {
                self?.connectionTest = .failure(error.description)
                return
            } catch {
                self?.connectionTest = .failure(KeyLoginError.couldNotCreateKey.description)
                return
            }
            guard let self else { return }
            let report = await self.engine.installKeyLogin(
                settings: settings,
                privateKeyPath: pair.privateKeyPath,
                publicKeyLine: pair.publicKeyLine,
                password: password
            )
            if let path = report.installedKeyPath {
                self.updateSettings { $0.sshKeyPath = path }
            }
            self.connectionTest = report.succeeded ? .success(report.message) : .failure(report.message)
            if report.succeeded {
                self.refreshAllQuietly()
            }
        }
    }

    func forgetBridgeLogin() {
        let path = Validation.trimmed(settings.sshKeyPath)
        guard !path.isEmpty else { return }
        guard bridgeSettingsAreValid else {
            connectionTest = .failure(Validation.settingsMessage(settings) ?? InputError.host.description)
            return
        }
        connectionTest = .running
        let settings = settings
        let directory = store.fileURL.deletingLastPathComponent()
        Task { [weak self] in
            guard let self else { return }
            guard let line = self.publicKeyLine(at: path) else {
                self.connectionTest = .failure("Couldn't read the SSH key, so the bridge login was left in place.")
                return
            }
            let report = await self.engine.removeLoginKey(settings: settings, publicKeyLine: line)
            guard report.succeeded else {
                self.connectionTest = .failure(report.message)
                return
            }
            if InstalledKey.isManaged(path: path, in: directory) {
                InstalledKey.removeManagedFiles(atPrivateKeyPath: path)
            }
            self.updatePreferences { $0.sshKeyPath = "" }
            self.connectionTest = .success(report.message)
        }
    }

    func testConnection(on bridge: Bridge) {
        let ssh = BridgeList.sshSettings(for: bridge, preferences: settings)
        guard Validation.settingsMessage(ssh) == nil else {
            connectionTest = .failure(Validation.settingsMessage(ssh) ?? InputError.host.description)
            return
        }
        connectionTest = .running
        Task { [weak self] in
            let report = await self?.engine.testConnection(settings: ssh)
            guard let self, let report else { return }
            self.connectionTest = report.succeeded ? .success(report.message) : .failure(report.message)
        }
    }

    func testConnection() {
        guard bridgeSettingsAreValid else {
            connectionTest = .failure(Validation.settingsMessage(settings) ?? InputError.host.description)
            return
        }
        connectionTest = .running
        let settings = settings
        Task { [weak self] in
            let report = await self?.engine.testConnection(settings: settings)
            guard let self, let report else { return }
            self.connectionTest = report.succeeded ? .success(report.message) : .failure(report.message)
        }
    }

    func forgetLogin(on bridge: Bridge) {
        let path = Validation.trimmed(bridge.sshKeyPath)
        guard !path.isEmpty else { return }
        let ssh = BridgeList.sshSettings(for: bridge, preferences: settings)
        guard Validation.settingsMessage(ssh) == nil else {
            connectionTest = .failure(Validation.settingsMessage(ssh) ?? InputError.host.description)
            return
        }
        connectionTest = .running
        let directory = store.fileURL.deletingLastPathComponent()
        Task { [weak self] in
            guard let self else { return }
            guard let line = self.publicKeyLine(at: path) else {
                self.connectionTest = .failure("Couldn't read the SSH key, so the bridge login was left in place.")
                return
            }
            let report = await self.engine.removeLoginKey(settings: ssh, publicKeyLine: line)
            guard report.succeeded else {
                self.connectionTest = .failure(report.message)
                return
            }
            if InstalledKey.isManaged(path: path, in: directory) {
                InstalledKey.removeManagedFiles(atPrivateKeyPath: path)
            }
            if self.bridges.count <= 1 {
                self.settings.sshKeyPath = ""
            }
            var updated = bridge
            updated.sshKeyPath = ""
            if let index = self.bridges.firstIndex(where: { $0.id == bridge.id }) {
                self.bridges[index] = updated
            }
            self.persist()
            self.connectionTest = .success(report.message)
        }
    }

    private func publicKeyLine(at path: String) -> String? {
        if let line = InstalledKey.publicKeyLine(besidePrivateKey: path) {
            return line
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        process.arguments = ["-y", "-f", path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        let line = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return KeyMaterial.isInstallablePublicKey(line) ? line : nil
    }

    private func begin(_ kind: Kind, device: Device) {
        operations[device.id]?.task.cancel()
        let generation = UUID()
        phases[device.id] = .working(WakeCopy.checking)
        let ssh: BridgeSettings
        if let bridge = BridgeList.bridge(for: device, in: bridges) {
            ssh = BridgeList.sshSettings(for: bridge, preferences: settings)
        } else if !Validation.trimmed(settings.host).isEmpty {
            ssh = settings
        } else {
            phases[device.id] = .failed("Set the bridge in Settings, then try again.")
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            switch kind {
            case .wake:
                await self.engine.wake(device: device, settings: ssh) { phase in
                    await self.record(phase, for: device.id, generation: generation)
                } onBroadcast: { broadcast in
                    await self.recordBroadcast(broadcast, for: device.id, generation: generation)
                }
            case .refresh:
                let phase = await self.engine.refresh(device: device, settings: ssh)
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
            WakeNotifier.announce(name: device.name, phase: phase)
        }
        if phase.isOnline, !phase.detail.hasPrefix("Already online") {
            MacOpener.open(device.openWhenOnline)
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
    }

    private func markAllUnknown() {
        for device in devices {
            phases[device.id] = .unknown
        }
    }

    private func startMenuRefreshLoop() {
        menuRefreshTask?.cancel()
        menuRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if Task.isCancelled { return }
                self?.refreshAllQuietly()
            }
        }
    }

    private func runBridgeLogin(_ bridge: Bridge, fileName: String, password: String) {
        let ssh = BridgeList.sshSettings(for: bridge, preferences: settings)
        guard Validation.settingsMessage(ssh) == nil else {
            connectionTest = .failure(Validation.settingsMessage(ssh) ?? InputError.host.description)
            return
        }
        connectionTest = .running
        let directory = store.fileURL.deletingLastPathComponent()
        Task { [weak self] in
            let pair: (privateKeyPath: String, publicKeyLine: String)
            do {
                pair = try ManagedKey.loadOrCreate(in: directory, fileName: fileName)
            } catch let error as KeyLoginError {
                self?.connectionTest = .failure(error.description)
                return
            } catch {
                self?.connectionTest = .failure(KeyLoginError.couldNotCreateKey.description)
                return
            }
            guard let self else { return }
            let report = await self.engine.installKeyLogin(
                settings: ssh,
                privateKeyPath: pair.privateKeyPath,
                publicKeyLine: pair.publicKeyLine,
                password: password
            )
            if let path = report.installedKeyPath {
                if let index = self.bridges.firstIndex(where: { $0.id == bridge.id }) {
                    self.bridges[index].sshKeyPath = path
                    self.persist()
                }
            }
            self.connectionTest = report.succeeded ? .success(report.message) : .failure(report.message)
            if report.succeeded { self.refreshAllQuietly() }
        }
    }

    private func persist() {
        if bridges.count <= 1 {
            bridges = BridgeList.reconcile(bridges: bridges, settings: settings)
            BridgeList.assignMissingIDs(devices: &devices, bridges: bridges)
        }
        if let first = bridges.first {
            settings.host = first.host
            settings.sshUser = first.sshUser
            settings.sshKeyPath = first.sshKeyPath
            settings.sshPort = first.sshPort
            settings.connectTimeoutSeconds = first.connectTimeoutSeconds
        }
        do {
            try store.save(PersistedState(devices: devices, settings: settings, bridges: bridges))
            saveError = nil
        } catch {
            saveError = "Couldn't save WakeBridge settings."
        }
    }
}

enum MacOpener {
    static func open(_ value: String) {
        guard let url = OpenLink.url(value) else { return }
        NSWorkspace.shared.open(url)
    }
}
