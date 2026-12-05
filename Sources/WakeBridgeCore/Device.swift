import Foundation

/// How the bridge decides a computer is online.
public enum OnlineCheck: Codable, Equatable, Sendable {
    case any
    case ping
    case port(Int)

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decodeIfPresent(String.self, forKey: .kind) ?? "any" {
        case "ping":
            self = .ping
        case "port":
            self = .port(try container.decodeIfPresent(Int.self, forKey: .port) ?? 3389)
        default:
            self = .any
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .any:
            try container.encode("any", forKey: .kind)
        case .ping:
            try container.encode("ping", forKey: .kind)
        case .port(let port):
            try container.encode("port", forKey: .kind)
            try container.encode(port, forKey: .port)
        }
    }

    public var summary: String {
        switch self {
        case .any:
            return "ping, remote desktop, or SSH"
        case .ping:
            return "ping"
        case .port(let port):
            return "port \(port)"
        }
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case port
    }
}

public struct Device: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var macAddress: String
    public var ipAddress: String
    public var broadcastAddress: String
    public var timeoutSeconds: Int
    public var includeInWakeAll: Bool
    public var lockBroadcast: Bool
    public var onlineCheck: OnlineCheck
    public var openWhenOnline: String
    public var icon: String
    public var bridgeID: UUID?

    public static let defaultBroadcast = "192.168.0.255"
    public static let defaultTimeoutSeconds = 90

    public init(
        id: UUID = UUID(),
        name: String,
        macAddress: String,
        ipAddress: String,
        broadcastAddress: String = Device.defaultBroadcast,
        timeoutSeconds: Int = Device.defaultTimeoutSeconds,
        includeInWakeAll: Bool = true,
        lockBroadcast: Bool = false,
        onlineCheck: OnlineCheck = .any,
        openWhenOnline: String = "",
        icon: String = DeviceIcon.pc.rawValue,
        bridgeID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.macAddress = macAddress
        self.ipAddress = ipAddress
        self.broadcastAddress = broadcastAddress
        self.timeoutSeconds = timeoutSeconds
        self.includeInWakeAll = includeInWakeAll
        self.lockBroadcast = lockBroadcast
        self.onlineCheck = onlineCheck
        self.openWhenOnline = openWhenOnline
        self.icon = icon
        self.bridgeID = bridgeID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        macAddress = try container.decodeIfPresent(String.self, forKey: .macAddress) ?? ""
        ipAddress = try container.decodeIfPresent(String.self, forKey: .ipAddress) ?? ""
        broadcastAddress = try container.decodeIfPresent(String.self, forKey: .broadcastAddress) ?? Self.defaultBroadcast
        timeoutSeconds = try container.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? Self.defaultTimeoutSeconds
        includeInWakeAll = try container.decodeIfPresent(Bool.self, forKey: .includeInWakeAll) ?? true
        lockBroadcast = try container.decodeIfPresent(Bool.self, forKey: .lockBroadcast) ?? false
        onlineCheck = try container.decodeIfPresent(OnlineCheck.self, forKey: .onlineCheck) ?? .any
        openWhenOnline = try container.decodeIfPresent(String.self, forKey: .openWhenOnline) ?? ""
        icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? DeviceIcon.pc.rawValue
        bridgeID = try container.decodeIfPresent(UUID.self, forKey: .bridgeID)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(macAddress, forKey: .macAddress)
        try container.encode(ipAddress, forKey: .ipAddress)
        try container.encode(broadcastAddress, forKey: .broadcastAddress)
        try container.encode(timeoutSeconds, forKey: .timeoutSeconds)
        try container.encode(includeInWakeAll, forKey: .includeInWakeAll)
        try container.encode(lockBroadcast, forKey: .lockBroadcast)
        try container.encode(onlineCheck, forKey: .onlineCheck)
        try container.encode(openWhenOnline, forKey: .openWhenOnline)
        try container.encode(icon, forKey: .icon)
        try container.encodeIfPresent(bridgeID, forKey: .bridgeID)
    }

    /// The device seeded on the first launch.
    public static func example() -> Device {
        Device(
            name: "Office PC",
            macAddress: "aa:bb:cc:dd:ee:ff",
            ipAddress: "192.168.1.10"
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case macAddress
        case ipAddress
        case broadcastAddress
        case timeoutSeconds
        case includeInWakeAll
        case lockBroadcast
        case onlineCheck
        case openWhenOnline
        case icon
        case bridgeID
    }
}
