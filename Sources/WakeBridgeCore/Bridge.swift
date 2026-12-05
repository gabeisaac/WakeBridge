import Foundation

/// One Linux machine that can send a wake packet onto its own network.
public struct Bridge: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var host: String
    public var sshUser: String
    public var sshKeyPath: String
    public var sshPort: Int
    public var connectTimeoutSeconds: Int

    public init(
        id: UUID = UUID(),
        name: String = "",
        host: String = "",
        sshUser: String = "",
        sshKeyPath: String = "",
        sshPort: Int = 22,
        connectTimeoutSeconds: Int = 8
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.sshUser = sshUser
        self.sshKeyPath = sshKeyPath
        self.sshPort = sshPort
        self.connectTimeoutSeconds = connectTimeoutSeconds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? ""
        sshUser = try container.decodeIfPresent(String.self, forKey: .sshUser) ?? ""
        sshKeyPath = try container.decodeIfPresent(String.self, forKey: .sshKeyPath) ?? ""
        sshPort = try container.decodeIfPresent(Int.self, forKey: .sshPort) ?? 22
        connectTimeoutSeconds = try container.decodeIfPresent(Int.self, forKey: .connectTimeoutSeconds) ?? 8
    }

    /// The name, or `user@host` when the name is blank.
    public var title: String {
        let trimmed = Validation.trimmed(name)
        if !trimmed.isEmpty { return trimmed }
        return address
    }

    public var address: String {
        let user = Validation.trimmed(sshUser)
        let host = Validation.trimmed(host)
        if user.isEmpty && host.isEmpty { return "Bridge not set" }
        return "\(user)@\(host)"
    }

    public var hasSavedLogin: Bool {
        !Validation.trimmed(host).isEmpty
            && !Validation.trimmed(sshUser).isEmpty
            && !Validation.trimmed(sshKeyPath).isEmpty
    }

    public func sameEndpoint(as other: Bridge) -> Bool {
        let host = Validation.trimmed(self.host)
        let user = Validation.trimmed(sshUser)
        guard !host.isEmpty, !user.isEmpty else { return false }
        return host.caseInsensitiveCompare(Validation.trimmed(other.host)) == .orderedSame
            && user == Validation.trimmed(other.sshUser)
            && sshPort == other.sshPort
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case host
        case sshUser = "user"
        case sshKeyPath
        case sshPort
        case connectTimeoutSeconds
    }
}

/// A bridge in an exported list. The login key is never included.
public struct PortableBridge: Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var host: String
    public var user: String
    public var sshPort: Int
    public var connectTimeoutSeconds: Int

    public init(bridge: Bridge) {
        id = bridge.id
        name = bridge.name
        host = bridge.host
        user = bridge.sshUser
        sshPort = bridge.sshPort
        connectTimeoutSeconds = bridge.connectTimeoutSeconds
    }
}

public enum MenuBarAttention {
    /// The menu bar icon stays quiet unless this is turned on and a computer is offline or a wake failed.
    public static func showsFailure(enabled: Bool, anyComputerFailed: Bool) -> Bool {
        enabled && anyComputerFailed
    }
}

public enum BridgeList {
    public static func showsChooser(_ bridges: [Bridge]) -> Bool {
        bridges.count >= 2
    }

    public static func bridge(for device: Device, in bridges: [Bridge]) -> Bridge? {
        if let id = device.bridgeID, let bridge = bridges.first(where: { $0.id == id }) {
            return bridge
        }
        return bridges.first
    }

    public static func sshSettings(for bridge: Bridge, preferences: BridgeSettings) -> BridgeSettings {
        var copy = preferences
        copy.host = bridge.host
        copy.sshUser = bridge.sshUser
        copy.sshKeyPath = bridge.sshKeyPath
        copy.sshPort = bridge.sshPort
        copy.connectTimeoutSeconds = bridge.connectTimeoutSeconds
        return copy
    }

    public static func status(of bridge: Bridge, details: [String]) -> String {
        if details.contains(SSHFailureFormatting.hostKeyChanged) {
            return "Host key changed"
        }
        if details.contains(SSHFailureFormatting.unknownHostKey) {
            return "Needs a login"
        }
        if bridge.hasSavedLogin { return "Ready" }
        if !Validation.trimmed(bridge.host).isEmpty, !Validation.trimmed(bridge.sshUser).isEmpty {
            return "Needs a login"
        }
        return "Not checked"
    }

    public static func isDuplicate(_ bridge: Bridge, in bridges: [Bridge]) -> Bool {
        bridges.contains { $0.id != bridge.id && $0.sameEndpoint(as: bridge) }
    }

    public static func removalTitle(name: String, computers: Int) -> String {
        if computers == 0 { return "Remove \(name)?" }
        if computers == 1 { return "Remove \(name) and its computer?" }
        return "Remove \(name) and its \(computers) computers?"
    }

    public static let removalDetail = "Removes them from WakeBridge. The login key on the bridge is left in place."

    /// One saved bridge keeps the fields the single-bridge screen edits. A blank setup stays an empty list.
    public static func reconcile(bridges: [Bridge], settings: BridgeSettings) -> [Bridge] {
        let hasMaterial = !Validation.trimmed(settings.host).isEmpty || !Validation.trimmed(settings.sshUser).isEmpty
        guard bridges.count <= 1 else { return bridges }
        guard hasMaterial || !bridges.isEmpty else { return [] }
        var bridge = bridges.first ?? Bridge()
        bridge.host = settings.host
        bridge.sshUser = settings.sshUser
        bridge.sshKeyPath = settings.sshKeyPath
        bridge.sshPort = settings.sshPort
        bridge.connectTimeoutSeconds = settings.connectTimeoutSeconds
        return [bridge]
    }

    public static func assignMissingIDs(devices: inout [Device], bridges: [Bridge]) {
        guard let first = bridges.first?.id else { return }
        for index in devices.indices where devices[index].bridgeID == nil {
            devices[index].bridgeID = first
        }
    }

    /// Turns an older save, which had one host on the settings, into the first bridge.
    public static func adopt(devices: [Device], bridges: [Bridge], settings: BridgeSettings) -> (devices: [Device], bridges: [Bridge], changed: Bool) {
        var devices = devices
        var bridges = bridges
        var changed = false
        if bridges.isEmpty {
            let hasMaterial = !Validation.trimmed(settings.host).isEmpty || !Validation.trimmed(settings.sshUser).isEmpty
            if hasMaterial {
                bridges = [Bridge(
                    host: settings.host,
                    sshUser: settings.sshUser,
                    sshKeyPath: settings.sshKeyPath,
                    sshPort: settings.sshPort,
                    connectTimeoutSeconds: settings.connectTimeoutSeconds
                )]
                changed = true
            }
        }
        let before = devices
        assignMissingIDs(devices: &devices, bridges: bridges)
        if devices != before { changed = true }
        return (devices, bridges, changed)
    }

    public static func managedFileName(for bridge: Bridge, primaryID: UUID?) -> String {
        if bridge.id == primaryID { return ManagedKey.fileName }
        return "id_ed25519-\(bridge.id.uuidString)"
    }
}
