import Foundation

public enum AppAppearance: String, Codable, Equatable, Sendable, CaseIterable {
    case system
    case light
    case dark
}

public struct BridgeSettings: Codable, Equatable, Sendable {
    public var host: String
    public var sshUser: String
    public var sshKeyPath: String
    public var launchAtLogin: Bool
    public var showDockIcon: Bool
    /// When true, opening the menu bar menu checks whether each device is online.
    public var refreshOnMenuOpen: Bool
    public var favoriteDeviceID: UUID?
    /// Right-click wakes every included computer. Off wakes the favorite only.
    public var rightClickWakesAll: Bool
    public var confirmWakeAll: Bool
    public var hotKeyEnabled: Bool
    public var hotKeyCode: Int
    public var hotKeyModifiers: Int
    public var notifyWhenOnline: Bool
    public var notifyWhenFailed: Bool
    public var notifyWhenAlreadyOnline: Bool
    public var showConnectionDetail: Bool
    public var sshPort: Int
    public var connectTimeoutSeconds: Int
    public var wakePacketCount: Int
    public var appearance: AppAppearance
    /// Off leaves the menu bar icon quiet when a computer is offline. On turns it red.
    public var showOfflineInMenuBar: Bool

    public static let defaultHost = ""
    public static let defaultUser = ""

    public init(
        host: String = BridgeSettings.defaultHost,
        sshUser: String = BridgeSettings.defaultUser,
        sshKeyPath: String = "",
        launchAtLogin: Bool = false,
        showDockIcon: Bool = false,
        refreshOnMenuOpen: Bool = false,
        favoriteDeviceID: UUID? = nil,
        rightClickWakesAll: Bool = true,
        confirmWakeAll: Bool = false,
        hotKeyEnabled: Bool = true,
        hotKeyCode: Int = HotKeyLabel.defaultCode,
        hotKeyModifiers: Int = HotKeyLabel.defaultModifiers,
        notifyWhenOnline: Bool = true,
        notifyWhenFailed: Bool = true,
        notifyWhenAlreadyOnline: Bool = false,
        showConnectionDetail: Bool = false,
        sshPort: Int = 22,
        connectTimeoutSeconds: Int = 8,
        wakePacketCount: Int = 3,
        appearance: AppAppearance = .system,
        showOfflineInMenuBar: Bool = false
    ) {
        self.host = host
        self.sshUser = sshUser
        self.sshKeyPath = sshKeyPath
        self.launchAtLogin = launchAtLogin
        self.showDockIcon = showDockIcon
        self.refreshOnMenuOpen = refreshOnMenuOpen
        self.favoriteDeviceID = favoriteDeviceID
        self.rightClickWakesAll = rightClickWakesAll
        self.confirmWakeAll = confirmWakeAll
        self.hotKeyEnabled = hotKeyEnabled
        self.hotKeyCode = hotKeyCode
        self.hotKeyModifiers = hotKeyModifiers
        self.notifyWhenOnline = notifyWhenOnline
        self.notifyWhenFailed = notifyWhenFailed
        self.notifyWhenAlreadyOnline = notifyWhenAlreadyOnline
        self.showConnectionDetail = showConnectionDetail
        self.sshPort = sshPort
        self.connectTimeoutSeconds = connectTimeoutSeconds
        self.wakePacketCount = wakePacketCount
        self.appearance = appearance
        self.showOfflineInMenuBar = showOfflineInMenuBar
    }

    /// A previous Connect installed a key for this host. The settings screen treats that as already connected.
    public var hasSavedLogin: Bool {
        !Validation.trimmed(host).isEmpty
            && !Validation.trimmed(sshUser).isEmpty
            && !Validation.trimmed(sshKeyPath).isEmpty
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? Self.defaultHost
        sshUser = try container.decodeIfPresent(String.self, forKey: .sshUser) ?? Self.defaultUser
        sshKeyPath = try container.decodeIfPresent(String.self, forKey: .sshKeyPath) ?? ""
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        showDockIcon = try container.decodeIfPresent(Bool.self, forKey: .showDockIcon) ?? false
        refreshOnMenuOpen = try container.decodeIfPresent(Bool.self, forKey: .refreshOnMenuOpen) ?? false
        favoriteDeviceID = try container.decodeIfPresent(UUID.self, forKey: .favoriteDeviceID)
        rightClickWakesAll = try container.decodeIfPresent(Bool.self, forKey: .rightClickWakesAll) ?? true
        confirmWakeAll = try container.decodeIfPresent(Bool.self, forKey: .confirmWakeAll) ?? false
        hotKeyEnabled = try container.decodeIfPresent(Bool.self, forKey: .hotKeyEnabled) ?? true
        hotKeyCode = try container.decodeIfPresent(Int.self, forKey: .hotKeyCode) ?? HotKeyLabel.defaultCode
        hotKeyModifiers = try container.decodeIfPresent(Int.self, forKey: .hotKeyModifiers) ?? HotKeyLabel.defaultModifiers
        notifyWhenOnline = try container.decodeIfPresent(Bool.self, forKey: .notifyWhenOnline) ?? true
        notifyWhenFailed = try container.decodeIfPresent(Bool.self, forKey: .notifyWhenFailed) ?? true
        notifyWhenAlreadyOnline = try container.decodeIfPresent(Bool.self, forKey: .notifyWhenAlreadyOnline) ?? false
        showConnectionDetail = try container.decodeIfPresent(Bool.self, forKey: .showConnectionDetail) ?? false
        sshPort = try container.decodeIfPresent(Int.self, forKey: .sshPort) ?? 22
        connectTimeoutSeconds = try container.decodeIfPresent(Int.self, forKey: .connectTimeoutSeconds) ?? 8
        wakePacketCount = try container.decodeIfPresent(Int.self, forKey: .wakePacketCount) ?? 3
        appearance = try container.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? .system
        showOfflineInMenuBar = try container.decodeIfPresent(Bool.self, forKey: .showOfflineInMenuBar) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(host, forKey: .host)
        try container.encode(sshUser, forKey: .sshUser)
        try container.encode(sshKeyPath, forKey: .sshKeyPath)
        try container.encode(launchAtLogin, forKey: .launchAtLogin)
        try container.encode(showDockIcon, forKey: .showDockIcon)
        try container.encode(refreshOnMenuOpen, forKey: .refreshOnMenuOpen)
        try container.encodeIfPresent(favoriteDeviceID, forKey: .favoriteDeviceID)
        try container.encode(rightClickWakesAll, forKey: .rightClickWakesAll)
        try container.encode(confirmWakeAll, forKey: .confirmWakeAll)
        try container.encode(hotKeyEnabled, forKey: .hotKeyEnabled)
        try container.encode(hotKeyCode, forKey: .hotKeyCode)
        try container.encode(hotKeyModifiers, forKey: .hotKeyModifiers)
        try container.encode(notifyWhenOnline, forKey: .notifyWhenOnline)
        try container.encode(notifyWhenFailed, forKey: .notifyWhenFailed)
        try container.encode(notifyWhenAlreadyOnline, forKey: .notifyWhenAlreadyOnline)
        try container.encode(showConnectionDetail, forKey: .showConnectionDetail)
        try container.encode(sshPort, forKey: .sshPort)
        try container.encode(connectTimeoutSeconds, forKey: .connectTimeoutSeconds)
        try container.encode(wakePacketCount, forKey: .wakePacketCount)
        try container.encode(appearance, forKey: .appearance)
        try container.encode(showOfflineInMenuBar, forKey: .showOfflineInMenuBar)
    }

    private enum CodingKeys: String, CodingKey {
        case host
        case sshUser = "user"
        case sshKeyPath
        case launchAtLogin
        case showDockIcon
        case refreshOnMenuOpen
        case favoriteDeviceID
        case rightClickWakesAll
        case confirmWakeAll
        case hotKeyEnabled
        case hotKeyCode
        case hotKeyModifiers
        case notifyWhenOnline
        case notifyWhenFailed
        case notifyWhenAlreadyOnline
        case showConnectionDetail
        case sshPort
        case connectTimeoutSeconds
        case wakePacketCount
        case appearance
        case showOfflineInMenuBar
    }
}

public struct PersistedState: Codable, Equatable, Sendable {
    public var devices: [Device]
    public var bridges: [Bridge]
    public var settings: BridgeSettings

    public init(devices: [Device], settings: BridgeSettings, bridges: [Bridge] = []) {
        let adopted = BridgeList.adopt(devices: devices, bridges: bridges, settings: settings)
        self.devices = adopted.devices
        self.bridges = adopted.bridges
        self.settings = settings
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        devices = try container.decodeIfPresent([Device].self, forKey: .devices) ?? []
        settings = try container.decodeIfPresent(BridgeSettings.self, forKey: .settings) ?? BridgeSettings()
        bridges = try container.decodeIfPresent([Bridge].self, forKey: .bridges) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(devices, forKey: .devices)
        try container.encode(bridges, forKey: .bridges)
        try container.encode(settings, forKey: .settings)
    }

    private enum CodingKeys: String, CodingKey {
        case devices
        case bridges
        case settings
    }
}
