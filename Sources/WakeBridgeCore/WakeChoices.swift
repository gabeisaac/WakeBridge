import Foundation

/// A link opened on the Mac after a wake finds the computer online.
public enum OpenLink {
    public static let allowedSchemes = ["http", "https", "vnc", "rdp", "ssh", "moonlight"]

    public static func message(_ value: String) -> String? {
        let trimmed = Validation.trimmed(value)
        if trimmed.isEmpty { return nil }
        guard url(trimmed) != nil else {
            return "Use a web, VNC, remote desktop, SSH, or Moonlight address."
        }
        return nil
    }

    public static func url(_ value: String) -> URL? {
        let trimmed = Validation.trimmed(value)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              allowedSchemes.contains(scheme),
              trimmed.lowercased().hasPrefix(scheme + "://"),
              trimmed.count > scheme.count + 3 else {
            return nil
        }
        return url
    }
}

public enum HotKeyLabel {
    /// Carbon `controlKey | optionKey`. Control-Option-W is the default shortcut.
    public static let defaultModifiers = 0x1800
    public static let defaultCode = 13

    public static func describe(code: Int, modifiers: Int) -> String {
        var parts: [String] = []
        if modifiers & 0x1000 != 0 { parts.append("Control") }
        if modifiers & 0x0800 != 0 { parts.append("Option") }
        if modifiers & 0x0200 != 0 { parts.append("Shift") }
        if modifiers & 0x0100 != 0 { parts.append("Command") }
        parts.append(keyName(code))
        return parts.joined(separator: "-")
    }

    public static func keyName(_ code: Int) -> String {
        let letters: [Int: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
            18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
            27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
            37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".",
            49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 53: "Escape",
            123: "Left", 124: "Right", 125: "Down", 126: "Up"
        ]
        return letters[code] ?? "Key \(code)"
    }
}

public enum WakeSelection {
    public static func favorite(in devices: [Device], id: UUID?) -> Device? {
        if let id, let device = devices.first(where: { $0.id == id }) {
            return device
        }
        return devices.first
    }

    public static func wakeAllTargets(in devices: [Device]) -> [Device] {
        devices.filter(\.includeInWakeAll)
    }

    /// Ask before Wake All asks for every included computer, including a list of one.
    public static func shouldConfirmWakeAll(enabled: Bool, targets: [Device]) -> Bool {
        enabled && !targets.isEmpty
    }

    public static func wakeAllConfirmationTitle(for targets: [Device]) -> String {
        if targets.count == 1, let name = targets.first?.name, !name.isEmpty {
            return "Wake \(name)?"
        }
        let count = targets.count
        return "Wake \(count) \(count == 1 ? "computer" : "computers")?"
    }

    public static func wakeAllConfirmationDetail(for targets: [Device]) -> String {
        if targets.count <= 1 {
            return "This sends a wake packet."
        }
        return targets.map(\.name).joined(separator: ", ")
    }

    public static func shouldNotify(_ phase: DevicePhase, settings: BridgeSettings) -> Bool {
        let alreadyOnline = phase.detail.hasPrefix("Already online")
        if alreadyOnline { return settings.notifyWhenAlreadyOnline }
        if phase.isOnline { return settings.notifyWhenOnline }
        if phase.isFailed { return settings.notifyWhenFailed }
        return false
    }
}

public struct PortableCopy: Codable, Equatable, Sendable {
    public var devices: [Device]
    public var host: String
    public var user: String
    public var bridges: [PortableBridge]

    public init(devices: [Device], host: String, user: String, bridges: [PortableBridge] = []) {
        self.devices = devices
        self.host = host
        self.user = user
        self.bridges = bridges
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        devices = try container.decodeIfPresent([Device].self, forKey: .devices) ?? []
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? ""
        user = try container.decodeIfPresent(String.self, forKey: .user) ?? ""
        bridges = try container.decodeIfPresent([PortableBridge].self, forKey: .bridges) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(devices, forKey: .devices)
        try container.encode(host, forKey: .host)
        try container.encode(user, forKey: .user)
        try container.encode(bridges, forKey: .bridges)
    }

    private enum CodingKeys: String, CodingKey {
        case devices
        case host
        case user
        case bridges
    }
}

public enum PortableCopyError: Error, Equatable, CustomStringConvertible {
    case containsKey
    case unreadable

    public var description: String {
        switch self {
        case .containsKey:
            return "That file contains a private key. WakeBridge will not import it."
        case .unreadable:
            return "That file is not a WakeBridge computer list."
        }
    }
}

public enum ImportMode: Equatable, Sendable {
    case replace
    case add
}

public enum PortableTransfer {
    public static func make(devices: [Device], settings: BridgeSettings, bridges: [Bridge] = []) -> PortableCopy {
        let listed = bridges.isEmpty ? BridgeList.reconcile(bridges: [], settings: settings) : bridges
        let first = listed.first
        return PortableCopy(
            devices: devices,
            host: first?.host ?? settings.host,
            user: first?.sshUser ?? settings.sshUser,
            bridges: listed.map(PortableBridge.init)
        )
    }

    public static func data(devices: [Device], settings: BridgeSettings, bridges: [Bridge] = []) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(make(devices: devices, settings: settings, bridges: bridges))
    }

    public static func load(_ data: Data) throws -> PortableCopy {
        let text = String(data: data, encoding: .utf8) ?? ""
        if text.contains("PRIVATE KEY") {
            throw PortableCopyError.containsKey
        }
        do {
            return try JSONDecoder().decode(PortableCopy.self, from: data)
        } catch {
            throw PortableCopyError.unreadable
        }
    }

    /// Applies a portable list. The SSH key path is never taken from the file.
    public static func apply(_ copy: PortableCopy, to state: PersistedState, mode: ImportMode) -> PersistedState {
        var settings = state.settings
        let host = Validation.trimmed(copy.host)
        let user = Validation.trimmed(copy.user)
        if !host.isEmpty { settings.host = host }
        if !user.isEmpty { settings.sshUser = user }
        var bridges = mergedBridges(copy, into: state.bridges, settings: settings, mode: mode)
        if let first = bridges.first {
            settings.host = first.host
            settings.sshUser = first.sshUser
            settings.sshKeyPath = first.sshKeyPath
            settings.sshPort = first.sshPort
            settings.connectTimeoutSeconds = first.connectTimeoutSeconds
        }
        var devices: [Device]
        switch mode {
        case .replace:
            devices = copy.devices.map { device in
                var copy = device
                copy.bridgeID = remap(copy.bridgeID, bridges: bridges, fallback: bridges.first?.id)
                return copy
            }
            if let favorite = settings.favoriteDeviceID, !devices.contains(where: { $0.id == favorite }) {
                settings.favoriteDeviceID = nil
            }
        case .add:
            let existing = Set(state.devices.compactMap { Validation.normalizedMAC($0.macAddress) })
            let newcomers = copy.devices.filter { device in
                guard let mac = Validation.normalizedMAC(device.macAddress) else { return false }
                return !existing.contains(mac)
            }.map { device in
                var copy = device
                copy.bridgeID = remap(copy.bridgeID, bridges: bridges, fallback: bridges.first?.id)
                return copy
            }
            devices = state.devices + newcomers
        }
        BridgeList.assignMissingIDs(devices: &devices, bridges: bridges)
        return PersistedState(devices: devices, settings: settings, bridges: bridges)
    }

    /// Keeps a login key already on this Mac when the host, user, and port match. A file never supplies a key.
    private static func mergedBridges(
        _ copy: PortableCopy,
        into existing: [Bridge],
        settings: BridgeSettings,
        mode: ImportMode
    ) -> [Bridge] {
        if copy.bridges.isEmpty {
            var carried = settings
            if !Validation.trimmed(copy.host).isEmpty { carried.host = copy.host }
            if !Validation.trimmed(copy.user).isEmpty { carried.sshUser = copy.user }
            if existing.count <= 1 {
                return BridgeList.reconcile(bridges: existing, settings: carried)
            }
            let incoming = Bridge(host: carried.host, sshUser: carried.sshUser, sshPort: carried.sshPort)
            if let match = existing.first(where: { $0.sameEndpoint(as: incoming) }) {
                return existing.map { bridge in
                    guard bridge.id == match.id else { return bridge }
                    var copy = bridge
                    copy.name = bridge.name
                    return copy
                }
            }
            return existing + [incoming]
        }
        let imported: [Bridge] = copy.bridges.map { item in
            let match = existing.first {
                $0.sameEndpoint(as: Bridge(host: item.host, sshUser: item.user, sshPort: item.sshPort))
            }
            return Bridge(
                id: match?.id ?? item.id,
                name: item.name,
                host: item.host,
                sshUser: item.user,
                sshKeyPath: match?.sshKeyPath ?? "",
                sshPort: item.sshPort,
                connectTimeoutSeconds: item.connectTimeoutSeconds
            )
        }
        switch mode {
        case .replace:
            return imported
        case .add:
            var merged = existing
            for bridge in imported where !merged.contains(where: { $0.id == bridge.id || $0.sameEndpoint(as: bridge) }) {
                merged.append(bridge)
            }
            return merged
        }
    }

    private static func remap(_ id: UUID?, bridges: [Bridge], fallback: UUID?) -> UUID? {
        if let id, bridges.contains(where: { $0.id == id }) { return id }
        return fallback
    }
}
