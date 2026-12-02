import Foundation

public struct InterfaceAddress: Equatable, Sendable {
    public var address: String
    public var prefix: Int
    public var broadcast: String
}

/// Reads `ip -o -4 addr show` and decides whether the bridge can reach a device.
public enum LAN {
    public static func parseAddresses(_ output: String) -> [InterfaceAddress] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            parseLine(String(line))
        }
    }

    /// The most specific interface whose subnet contains `deviceIP`.
    public static func matching(_ interfaces: [InterfaceAddress], deviceIP: String) -> InterfaceAddress? {
        guard let device = ipv4(deviceIP) else { return nil }
        return interfaces
            .filter { contains($0, device: device) }
            .max { $0.prefix < $1.prefix }
    }

    public static func failureMessage(
        deviceIP: String,
        interfaces: [InterfaceAddress],
        seconds: Int,
        check: OnlineCheck = .any
    ) -> String {
        let base = "\(WakeCopy.noResponse(seconds)) The check was \(check.summary)."
        if let match = matching(interfaces, deviceIP: deviceIP) {
            return "\(base) The bridge is on \(match.address)/\(match.prefix). Check that Wake-on-LAN is enabled, and that the MAC is the ethernet adapter rather than Wi-Fi."
        }
        let seen = interfaces.map { "\($0.address)/\($0.prefix)" }
        if seen.isEmpty {
            return "\(base) Check that Wake-on-LAN is enabled, and that the MAC is the ethernet adapter rather than Wi-Fi."
        }
        return "\(base) The bridge is on \(seen.joined(separator: ", ")), which does not include \(deviceIP)."
    }

    private static func parseLine(_ line: String) -> InterfaceAddress? {
        let pattern = #"inet (\d{1,3}(?:\.\d{1,3}){3})/(\d{1,2}) brd (\d{1,3}(?:\.\d{1,3}){3})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let addressRange = Range(match.range(at: 1), in: line),
              let prefixRange = Range(match.range(at: 2), in: line),
              let broadcastRange = Range(match.range(at: 3), in: line),
              let prefix = Int(line[prefixRange]),
              (0...32).contains(prefix) else {
            return nil
        }
        let address = String(line[addressRange])
        let broadcast = String(line[broadcastRange])
        guard Validation.isValidIPv4(address), Validation.isValidIPv4(broadcast) else { return nil }
        return InterfaceAddress(address: address, prefix: prefix, broadcast: broadcast)
    }

    private static func contains(_ interface: InterfaceAddress, device: UInt32) -> Bool {
        guard let network = ipv4(interface.address) else { return false }
        let mask = prefixMask(interface.prefix)
        return (network & mask) == (device & mask)
    }

    private static func prefixMask(_ prefix: Int) -> UInt32 {
        guard prefix > 0 else { return 0 }
        return UInt32.max << (32 - prefix)
    }

    private static func ipv4(_ address: String) -> UInt32? {
        let parts = address.split(separator: ".").compactMap { UInt32($0) }
        guard parts.count == 4, parts.allSatisfy({ $0 < 256 }) else { return nil }
        return (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]
    }
}
