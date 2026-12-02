import Foundation

public enum InputError: Error, Equatable, CustomStringConvertible {
    case host
    case sshUser
    case ipAddress
    case macAddress
    case broadcastAddress
    case sshKeyPath
    case publicKey
    case name
    case timeout

    public var description: String {
        switch self {
        case .host:
            return "Enter the bridge hostname."
        case .sshUser:
            return "Enter the SSH user."
        case .ipAddress:
            return "Enter an IPv4 address like 192.168.0.102."
        case .macAddress:
            return "Enter a MAC address like aa:bb:cc:dd:ee:ff."
        case .broadcastAddress:
            return "Enter a broadcast address like 192.168.0.255."
        case .sshKeyPath:
            return "SSH key path must be an absolute path."
        case .publicKey:
            return "The SSH public key is not in a form WakeBridge can install."
        case .name:
            return "Enter a name."
        case .timeout:
            return "Timeout must be between 3 and 600 seconds."
        }
    }
}

/// Strict checks used before any string is placed into an SSH argument.
public enum Validation {
    public static let minimumTimeout = 3
    public static let maximumTimeout = 600
    public static let maximumNameLength = 64

    public static func isValidIPv4(_ value: String) -> Bool {
        wholeMatch(ipv4Regex, value)
    }

    public static func isValidMAC(_ value: String) -> Bool {
        normalizedMAC(value) != nil
    }

    /// Lowercase colon-separated form, or nil when the address is not strict.
    public static func normalizedMAC(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let hex: String
        if wholeMatch(colonMACRegex, trimmed) {
            hex = trimmed.replacingOccurrences(of: ":", with: "")
        } else if wholeMatch(hyphenMACRegex, trimmed) {
            hex = trimmed.replacingOccurrences(of: "-", with: "")
        } else {
            return nil
        }
        let pairs = stride(from: 0, to: hex.count, by: 2).map { index -> String in
            let start = hex.index(hex.startIndex, offsetBy: index)
            let end = hex.index(start, offsetBy: 2)
            return String(hex[start..<end])
        }
        return pairs.joined(separator: ":").lowercased()
    }

    public static func isValidHost(_ value: String) -> Bool {
        let host = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, host.count <= 253 else { return false }
        if isValidIPv4(host) { return true }
        return wholeMatch(hostnameRegex, host)
    }

    public static func isValidUser(_ value: String) -> Bool {
        wholeMatch(userRegex, value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Empty means "use the keys ssh would use on its own".
    public static func isValidKeyPath(_ value: String) -> Bool {
        if value.isEmpty { return true }
        guard value.hasPrefix("/"), value.count > 1, !value.hasSuffix("/") else { return false }
        return !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || $0 == "\\" }
    }

    public static func isValidName(_ value: String) -> Bool {
        nameMessage(value) == nil
    }

    public static func isValidTimeout(_ seconds: Int) -> Bool {
        (minimumTimeout...maximumTimeout).contains(seconds)
    }

    public static func hostMessage(_ value: String) -> String? {
        isValidHost(value) ? nil : InputError.host.description
    }

    public static func userMessage(_ value: String) -> String? {
        isValidUser(value) ? nil : InputError.sshUser.description
    }

    public static func keyPathMessage(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        return isValidKeyPath(trimmed) ? nil : InputError.sshKeyPath.description
    }

    public static func ipv4Message(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return isValidIPv4(trimmed) ? nil : InputError.ipAddress.description
    }

    public static func broadcastMessage(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return isValidIPv4(trimmed) ? nil : InputError.broadcastAddress.description
    }

    public static func macMessage(_ value: String) -> String? {
        normalizedMAC(value) == nil ? InputError.macAddress.description : nil
    }

    public static func nameMessage(_ value: String) -> String? {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return InputError.name.description }
        if name.count > maximumNameLength { return "Name must be \(maximumNameLength) characters or fewer." }
        if name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return "Name cannot contain control characters."
        }
        return nil
    }

    public static func timeoutMessage(_ seconds: Int) -> String? {
        isValidTimeout(seconds) ? nil : InputError.timeout.description
    }

    public static func portMessage(_ port: Int) -> String? {
        (1...65535).contains(port) ? nil : "Port must be between 1 and 65535."
    }

    public static func connectTimeoutMessage(_ seconds: Int) -> String? {
        (3...60).contains(seconds) ? nil : "Connect timeout must be between 3 and 60 seconds."
    }

    public static func packetCountMessage(_ count: Int) -> String? {
        (1...8).contains(count) ? nil : "Send between 1 and 8 wake packets."
    }

    public static func settingsMessage(_ settings: BridgeSettings) -> String? {
        if let message = hostMessage(settings.host) { return message }
        if let message = userMessage(settings.sshUser) { return message }
        if let message = keyPathMessage(settings.sshKeyPath) { return message }
        if let message = portMessage(settings.sshPort) { return message }
        if let message = connectTimeoutMessage(settings.connectTimeoutSeconds) { return message }
        if let message = packetCountMessage(settings.wakePacketCount) { return message }
        return nil
    }

    public static func deviceMessage(_ device: Device) -> String? {
        if let message = nameMessage(device.name) { return message }
        if let message = macMessage(device.macAddress) { return message }
        if let message = ipv4Message(device.ipAddress) { return message }
        if let message = broadcastMessage(device.broadcastAddress) { return message }
        if let message = timeoutMessage(device.timeoutSeconds) { return message }
        if case .port(let port) = device.onlineCheck, let message = portMessage(port) { return message }
        if let message = OpenLink.message(device.openWhenOnline) { return message }
        return nil
    }

    public static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func wholeMatch(_ regex: NSRegularExpression, _ value: String) -> Bool {
        let range = NSRange(value.startIndex..., in: value)
        guard let match = regex.firstMatch(in: value, options: [], range: range) else { return false }
        return match.range == range
    }

    private static let ipv4Regex = compile(
        #"^(?:(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])\.){3}(?:25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])$"#
    )
    private static let colonMACRegex = compile(#"^(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$"#)
    private static let hyphenMACRegex = compile(#"^(?:[0-9A-Fa-f]{2}-){5}[0-9A-Fa-f]{2}$"#)
    private static let hostnameRegex = compile(
        #"^(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)*[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$"#
    )
    private static let userRegex = compile(#"^[A-Za-z_][A-Za-z0-9._-]{0,31}$"#)

    private static func compile(_ pattern: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern)
        } catch {
            preconditionFailure("Invalid validation pattern \(pattern): \(error)")
        }
    }
}
