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

/// One computer the bridge found on its own local network.
public struct DiscoveredDevice: Equatable, Sendable, Identifiable {
    public var ipAddress: String
    public var macAddress: String
    public var broadcastAddress: String

    public var id: String { macAddress }

    public init(ipAddress: String, macAddress: String, broadcastAddress: String) {
        self.ipAddress = ipAddress
        self.macAddress = macAddress
        self.broadcastAddress = broadcastAddress
    }
}

/// The part of a local network a scan will ping.
public struct ScanRange: Equatable, Sendable {
    public var label: String
    public var broadcast: String
    public var hosts: [String]

    public init(label: String, broadcast: String, hosts: [String]) {
        self.label = label
        self.broadcast = broadcast
        self.hosts = hosts
    }
}

public struct NetworkScanResult: Equatable, Sendable {
    public var devices: [DiscoveredDevice]
    public var summary: String
    public var message: String?

    public init(devices: [DiscoveredDevice], summary: String, message: String?) {
        self.devices = devices
        self.summary = summary
        self.message = message
    }
}

public extension LAN {
    /// Enough for two home networks. A wider subnet is narrowed to the /24 the bridge is on.
    static let maximumScanHosts = 512

    /// Private networks only. Tailscale and loopback are left out, because wake packets stay on the local wire.
    static func scanRanges(in interfaces: [InterfaceAddress]) -> [ScanRange] {
        var ranges: [ScanRange] = []
        var seen = Set<String>()
        var remaining = maximumScanHosts
        for interface in interfaces {
            guard remaining > 0, isPrivate(interface.address), let range = hostRange(interface) else { continue }
            guard seen.insert(range.label).inserted else { continue }
            let hosts = Array(range.hosts.prefix(remaining))
            guard !hosts.isEmpty else { continue }
            remaining -= hosts.count
            ranges.append(ScanRange(label: range.label, broadcast: range.broadcast, hosts: hosts))
        }
        return ranges
    }

    /// Reads `ip neigh`. Keeps addresses from the scan that have a real Ethernet address.
    static func parseNeighbors(_ output: String, ranges: [ScanRange]) -> [DiscoveredDevice] {
        let allowed = Set(ranges.flatMap(\.hosts))
        var seen = Set<String>()
        var found: [DiscoveredDevice] = []
        for line in output.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let address = parts.first, allowed.contains(address),
                  let marker = parts.firstIndex(of: "lladdr"),
                  marker + 1 < parts.count,
                  let mac = Validation.normalizedMAC(parts[marker + 1]) else {
                continue
            }
            let state = parts.last ?? ""
            if state == "FAILED" || state == "INCOMPLETE" { continue }
            if mac == "ff:ff:ff:ff:ff:ff" || mac == "00:00:00:00:00:00" || mac.hasPrefix("01:00:5e") { continue }
            guard seen.insert(mac).inserted else { continue }
            let broadcast = ranges.first { $0.hosts.contains(address) }?.broadcast ?? Device.defaultBroadcast
            found.append(DiscoveredDevice(ipAddress: address, macAddress: mac, broadcastAddress: broadcast))
        }
        return found.sorted { ipSort($0.ipAddress) < ipSort($1.ipAddress) }
    }

    private static func hostRange(_ interface: InterfaceAddress) -> ScanRange? {
        guard let address = ipv4(interface.address), (8...32).contains(interface.prefix) else { return nil }
        let prefix = max(interface.prefix, 24)
        guard prefix < 32 else { return nil }
        let mask = prefixMask(prefix)
        let network = address & mask
        let broadcast = network | ~mask
        var hosts: [String] = []
        var host = network &+ 1
        while host < broadcast && hosts.count < maximumScanHosts {
            if host != address {
                hosts.append(format(host))
            }
            host &+= 1
        }
        return ScanRange(label: "\(format(network))/\(prefix)", broadcast: format(broadcast), hosts: hosts)
    }

    private static func isPrivate(_ address: String) -> Bool {
        guard let value = ipv4(address) else { return false }
        let first = value >> 24
        let second = (value >> 16) & 0xff
        if first == 10 { return true }
        if first == 192 && second == 168 { return true }
        if first == 172 && (16...31).contains(Int(second)) { return true }
        return false
    }

    private static func format(_ value: UInt32) -> String {
        "\(value >> 24).\((value >> 16) & 255).\((value >> 8) & 255).\(value & 255)"
    }

    private static func ipSort(_ address: String) -> UInt32 {
        ipv4(address) ?? 0
    }
}
