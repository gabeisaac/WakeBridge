import Foundation

public struct SSHCommand: Equatable, Sendable {
    public var launchPath: String
    public var arguments: [String]

    public init(launchPath: String = "/usr/bin/ssh", arguments: [String]) {
        self.launchPath = launchPath
        self.arguments = arguments
    }

    public var remoteCommand: String {
        arguments.last ?? ""
    }

    public var destination: String {
        guard arguments.count >= 2 else { return "" }
        return arguments[arguments.count - 2]
    }
}

/// Builds `/usr/bin/ssh` argument lists. Every interpolated value is validated first.
/// The remote command is one argument, so the Mac never runs it through a shell.
public enum CommandBuilder {
    public static let sshPath = "/usr/bin/ssh"

    public static func ping(ip: String, settings: BridgeSettings) throws -> SSHCommand {
        let address = Validation.trimmed(ip)
        guard Validation.isValidIPv4(address) else { throw InputError.ipAddress }
        // `-W 2` is seconds on Linux, which is where this ping runs.
        return try remote(settings, "ping -c 1 -W 2 \(address)")
    }

    /// Online when the device's check answers. The default is ping, remote desktop, or SSH.
    public static func reachability(
        ip: String,
        settings: BridgeSettings,
        check: OnlineCheck = .any
    ) throws -> SSHCommand {
        let address = Validation.trimmed(ip)
        guard Validation.isValidIPv4(address) else { throw InputError.ipAddress }
        let script: String
        switch check {
        case .ping:
            script = "if ping -c 1 -W 2 \(address) >/dev/null 2>&1; then exit 0; fi; exit 1"
        case .port(let port):
            let safe = (1...65535).contains(port) ? port : 3389
            script = "if timeout 2 bash -c 'echo >/dev/tcp/\(address)/\(safe)' >/dev/null 2>&1; then exit 0; fi; exit 1"
        case .any:
            script = """
            if ping -c 1 -W 2 \(address) >/dev/null 2>&1; then exit 0; fi; \
            if timeout 2 bash -c 'echo >/dev/tcp/\(address)/3389' >/dev/null 2>&1; then exit 0; fi; \
            if timeout 2 bash -c 'echo >/dev/tcp/\(address)/22' >/dev/null 2>&1; then exit 0; fi; \
            exit 1
            """
        }
        return try remote(settings, script)
    }

    public static func wake(mac: String, broadcast: String, settings: BridgeSettings) throws -> SSHCommand {
        try remote(settings, try packet(mac: mac, broadcast: broadcast))
    }

    /// Magic packets, one second apart, in a single SSH session. The default count is three.
    public static func wakeBurst(mac: String, broadcast: String, settings: BridgeSettings) throws -> SSHCommand {
        let one = try packet(mac: mac, broadcast: broadcast)
        let count = min(8, max(1, settings.wakePacketCount))
        var pieces: [String] = []
        for index in 0..<count {
            if index > 0 { pieces.append("sleep 1") }
            pieces.append("\(one) || exit $?")
        }
        return try remote(settings, pieces.joined(separator: "; "))
    }

    public static func interfaceAddresses(settings: BridgeSettings) throws -> SSHCommand {
        try remote(settings, "ip -o -4 addr show")
    }

    /// Pings each validated address, then prints the bridge's neighbor table. The list is built here, not from typed text.
    public static func neighborProbe(hosts: [String], settings: BridgeSettings) throws -> SSHCommand {
        guard !hosts.isEmpty, hosts.count <= LAN.maximumScanHosts else { throw InputError.ipAddress }
        for host in hosts {
            guard Validation.isValidIPv4(host) else { throw InputError.ipAddress }
        }
        let pings = hosts.map { "ping -c 1 -W 1 \($0) >/dev/null 2>&1 &" }.joined(separator: " ")
        return try remote(settings, "\(pings) wait; ip neigh show")
    }

    private static func packet(mac: String, broadcast: String) throws -> String {
        guard let normalizedMAC = Validation.normalizedMAC(mac) else { throw InputError.macAddress }
        let broadcastAddress = Validation.trimmed(broadcast)
        guard Validation.isValidIPv4(broadcastAddress) else { throw InputError.broadcastAddress }
        return "wakeonlan -i \(broadcastAddress) \(normalizedMAC)"
    }

    public static func echo(settings: BridgeSettings) throws -> SSHCommand {
        try remote(settings, "echo ok")
    }

    /// Saves a previously unseen host key, the same choice Terminal offers on the first connection.
    /// A changed key is still rejected.
    public static func echoTrustingNewHost(settings: BridgeSettings) throws -> SSHCommand {
        try remote(settings, "echo ok", extraOptions: ["StrictHostKeyChecking=accept-new"])
    }

    /// Removes the bridge from `~/.ssh/known_hosts` so it can be trusted again.
    public static func forgetKnownHost(settings: BridgeSettings) throws -> SSHCommand {
        let host = Validation.trimmed(settings.host)
        guard Validation.isValidHost(host) else { throw InputError.host }
        let port = (1...65535).contains(settings.sshPort) ? settings.sshPort : 22
        let target = port == 22 ? host : "[\(host)]:\(port)"
        return SSHCommand(launchPath: "/usr/bin/ssh-keygen", arguments: ["-R", target])
    }

    /// One password login that appends a validated public key to the bridge's `authorized_keys`.
    /// The password itself is not part of this command.
    /// Removes one validated public key. The command uses the saved key login, not a password.
    public static func removeAuthorizedKey(settings: BridgeSettings, publicKeyLine: String) throws -> SSHCommand {
        guard KeyMaterial.isInstallablePublicKey(publicKeyLine) else { throw InputError.publicKey }
        return try remote(settings, KeyMaterial.removeAuthorizedKeyCommand(publicKeyLine: publicKeyLine))
    }

    public static func installAuthorizedKey(settings: BridgeSettings, publicKeyLine: String) throws -> SSHCommand {
        guard KeyMaterial.isInstallablePublicKey(publicKeyLine) else { throw InputError.publicKey }
        let host = Validation.trimmed(settings.host)
        let user = Validation.trimmed(settings.sshUser)
        guard Validation.isValidHost(host) else { throw InputError.host }
        guard Validation.isValidUser(user) else { throw InputError.sshUser }
        var arguments = [
            "-o", "BatchMode=no",
            "-o", "ConnectTimeout=\(connectTimeout(settings))",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "PreferredAuthentications=keyboard-interactive,password",
            "-o", "PubkeyAuthentication=no",
            "-o", "NumberOfPasswordPrompts=1"
        ]
        arguments.append(contentsOf: portArguments(settings))
        arguments.append("\(user)@\(host)")
        arguments.append(KeyMaterial.authorizedKeysCommand(publicKeyLine: publicKeyLine))
        return SSHCommand(launchPath: sshPath, arguments: arguments)
    }

    public static func whichWakeOnLan(settings: BridgeSettings) throws -> SSHCommand {
        try remote(settings, "command -v wakeonlan")
    }

    /// Fixed remote script. The sudo password is not part of this command; it is written to the remote command's stdin.
    public static let wakeOnLanInstallCommand = """
    if command -v wakeonlan >/dev/null 2>&1; then command -v wakeonlan; exit 0; fi; \
    if ! command -v apt-get >/dev/null 2>&1; then echo no-apt >&2; exit 2; fi; \
    if sudo -n env DEBIAN_FRONTEND=noninteractive apt-get install -y wakeonlan >/dev/null; then command -v wakeonlan; exit 0; fi; \
    sudo -S -p "" env DEBIAN_FRONTEND=noninteractive apt-get install -y wakeonlan >/dev/null; \
    command -v wakeonlan
    """

    public static func installWakeOnLan(settings: BridgeSettings) throws -> SSHCommand {
        try remote(settings, wakeOnLanInstallCommand)
    }

    private static func remote(
        _ settings: BridgeSettings,
        _ command: String,
        extraOptions: [String] = []
    ) throws -> SSHCommand {
        let host = Validation.trimmed(settings.host)
        let user = Validation.trimmed(settings.sshUser)
        guard Validation.isValidHost(host) else { throw InputError.host }
        guard Validation.isValidUser(user) else { throw InputError.sshUser }

        var arguments = [
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=\(connectTimeout(settings))"
        ]
        for option in extraOptions {
            arguments.append("-o")
            arguments.append(option)
        }
        arguments.append(contentsOf: portArguments(settings))

        let keyPath = Validation.trimmed(settings.sshKeyPath)
        if !keyPath.isEmpty {
            guard Validation.isValidKeyPath(keyPath) else { throw InputError.sshKeyPath }
            arguments.append("-o")
            arguments.append("IdentitiesOnly=yes")
            arguments.append("-i")
            arguments.append(keyPath)
        }

        arguments.append("\(user)@\(host)")
        arguments.append(command)
        return SSHCommand(launchPath: sshPath, arguments: arguments)
    }

    private static func connectTimeout(_ settings: BridgeSettings) -> Int {
        (3...60).contains(settings.connectTimeoutSeconds) ? settings.connectTimeoutSeconds : 8
    }

    /// `-p` is omitted for port 22 so the usual command stays the same.
    private static func portArguments(_ settings: BridgeSettings) -> [String] {
        let port = (1...65535).contains(settings.sshPort) ? settings.sshPort : 22
        guard port != 22 else { return [] }
        return ["-p", String(port)]
    }
}
