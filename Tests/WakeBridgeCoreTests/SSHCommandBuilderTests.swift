import Foundation
import Testing
@testable import WakeBridgeCore

struct SSHCommandBuilderTests {
    @Test func pingCommand() throws {
        let command = try CommandBuilder.ping(ip: "192.168.0.102", settings: sampleSettings())
        #expect(command.launchPath == "/usr/bin/ssh")
        #expect(
            command.arguments == [
                "-o", "BatchMode=yes",
                "-o", "ConnectTimeout=8",
                "wake@bridge.example",
                "ping -c 1 -W 2 192.168.0.102"
            ]
        )
        #expect(!command.arguments.contains("/bin/sh"))
        #expect(!command.arguments.contains("-i"))
    }

    @Test func wakeCommandNormalizesMACAndOmitsKeyByDefault() throws {
        let command = try CommandBuilder.wake(
            mac: "AA-BB-CC-DD-EE-FF",
            broadcast: "192.168.0.255",
            settings: sampleSettings()
        )
        #expect(command.remoteCommand == "wakeonlan -i 192.168.0.255 aa:bb:cc:dd:ee:ff")
        #expect(command.destination == "wake@bridge.example")
    }

    @Test func keyPathIsItsOwnArgument() throws {
        var settings = sampleSettings()
        settings.sshKeyPath = "/Users/example/My Keys/id_ed25519"
        let command = try CommandBuilder.ping(ip: "10.0.0.8", settings: settings)
        #expect(
            command.arguments == [
                "-o", "BatchMode=yes",
                "-o", "ConnectTimeout=8",
                "-o", "IdentitiesOnly=yes",
                "-i", "/Users/example/My Keys/id_ed25519",
                "wake@bridge.example",
                "ping -c 1 -W 2 10.0.0.8"
            ]
        )
    }

    @Test func blankKeyPathIsOmitted() throws {
        var settings = sampleSettings()
        settings.sshKeyPath = "   "
        let command = try CommandBuilder.echo(settings: settings)
        #expect(command.remoteCommand == "echo ok")
        #expect(!command.arguments.contains("-i"))
    }

    @Test func statusCommands() throws {
        let which = try CommandBuilder.whichWakeOnLan(settings: sampleSettings())
        #expect(which.remoteCommand == "command -v wakeonlan")
        #expect(which.arguments[0] == "-o")
        #expect(which.arguments[1] == "BatchMode=yes")
        #expect(which.arguments[3] == "ConnectTimeout=8")

        let install = try CommandBuilder.installWakeOnLan(settings: sampleSettings())
        #expect(install.remoteCommand == CommandBuilder.wakeOnLanInstallCommand)
        #expect(install.remoteCommand.contains("sudo -n env DEBIAN_FRONTEND=noninteractive apt-get install -y wakeonlan"))
        #expect(install.remoteCommand.contains("sudo -S -p \"\" env DEBIAN_FRONTEND=noninteractive apt-get install -y wakeonlan"))
        #expect(install.remoteCommand.contains("echo no-apt >&2"))
        #expect(!install.remoteCommand.contains("one-time-secret"))
        #expect(install.arguments.contains("BatchMode=yes"))
    }

    @Test func rejectsInjectionBeforeBuildingACommand() {
        let payloads = [
            "192.168.0.1;id",
            "192.168.0.1 && id",
            "192.168.0.1$(id)",
            "192.168.0.1`id`",
            "192.168.0.1|id",
            "192.168.0.1\nid"
        ]
        for payload in payloads {
            #expect(throws: InputError.ipAddress) {
                try CommandBuilder.ping(ip: payload, settings: sampleSettings())
            }
        }

        #expect(throws: InputError.macAddress) {
            try CommandBuilder.wake(
                mac: "00:11:22:33:44:55;reboot",
                broadcast: "192.168.0.255",
                settings: sampleSettings()
            )
        }
        #expect(throws: InputError.broadcastAddress) {
            try CommandBuilder.wake(
                mac: "00:11:22:33:44:55",
                broadcast: "192.168.0.255 && id",
                settings: sampleSettings()
            )
        }

        var hostile = sampleSettings()
        hostile.host = "bridge.example;touch /tmp/pwn"
        #expect(throws: InputError.host) {
            try CommandBuilder.echo(settings: hostile)
        }

        hostile = sampleSettings()
        hostile.sshUser = "wake;id"
        #expect(throws: InputError.sshUser) {
            try CommandBuilder.echo(settings: hostile)
        }

        hostile = sampleSettings()
        hostile.sshKeyPath = "-oProxyCommand=id"
        #expect(throws: InputError.sshKeyPath) {
            try CommandBuilder.echo(settings: hostile)
        }
    }

    @Test func remoteCommandsStayPlainTokens() throws {
        let ping = try CommandBuilder.ping(ip: " 192.168.0.102 ", settings: sampleSettings())
        #expect(ping.remoteCommand == "ping -c 1 -W 2 192.168.0.102")

        let wake = try CommandBuilder.wake(
            mac: "AA:BB:CC:DD:EE:FF",
            broadcast: "192.168.0.255",
            settings: sampleSettings()
        )
        #expect(wake.remoteCommand == "wakeonlan -i 192.168.0.255 aa:bb:cc:dd:ee:ff")
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.:- ")
        #expect(wake.remoteCommand.unicodeScalars.allSatisfy { allowed.contains($0) })
    }

    @Test func burstSendsThreePacketsAndRejectsAHostileMAC() throws {
        let command = try CommandBuilder.wakeBurst(
            mac: "AA:BB:CC:DD:EE:FF",
            broadcast: "192.168.0.255",
            settings: sampleSettings()
        )
        let packet = "wakeonlan -i 192.168.0.255 aa:bb:cc:dd:ee:ff"
        #expect(command.remoteCommand.components(separatedBy: packet).count == 4)
        #expect(command.remoteCommand.contains("sleep 1"))
        #expect(throws: InputError.macAddress) {
            try CommandBuilder.wakeBurst(mac: "00:11:22:33:44:55;id", broadcast: "192.168.0.255", settings: sampleSettings())
        }
    }

    @Test func lanPicksTheMatchingBroadcast() {
        let output = """
        1: lo    inet 127.0.0.1/8 brd 127.255.255.255 scope host lo
        2: eth0    inet 192.168.0.10/24 brd 192.168.0.255 scope global eth0
        3: tailscale0    inet 100.95.1.2/32 brd 100.95.1.2 scope global tailscale0
        """
        let interfaces = LAN.parseAddresses(output)
        let match = LAN.matching(interfaces, deviceIP: "192.168.0.102")
        #expect(match?.broadcast == "192.168.0.255")
        #expect(LAN.matching(interfaces, deviceIP: "10.1.1.4") == nil)
    }

    @Test func wakeLinkReadsTheDeviceName() {
        let url = URL(string: "wakebridge://wake/Office-PC")!
        #expect(WakeLink.target(in: url) == "Office-PC")
        let spaced = URL(string: "wakebridge://wake/Office%20PC")!
        #expect(WakeLink.target(in: spaced) == "Office PC")
        #expect(WakeLink.target(in: URL(string: "https://example.com/wake")!) == nil)
    }

    @Test func trustCommandAcceptsANewHostKeyOnly() throws {
        let command = try CommandBuilder.echoTrustingNewHost(settings: sampleSettings())
        #expect(
            command.arguments == [
                "-o", "BatchMode=yes",
                "-o", "ConnectTimeout=8",
                "-o", "StrictHostKeyChecking=accept-new",
                "wake@bridge.example",
                "echo ok"
            ]
        )
    }

    @Test func forgetKnownHostUsesSshKeygen() throws {
        let command = try CommandBuilder.forgetKnownHost(settings: sampleSettings())
        #expect(command.launchPath == "/usr/bin/ssh-keygen")
        #expect(command.arguments == ["-R", "bridge.example"])

        var hostile = sampleSettings()
        hostile.host = "host;rm"
        #expect(throws: InputError.host) {
            try CommandBuilder.forgetKnownHost(settings: hostile)
        }
    }

    @Test func installCommandCarriesThePublicKeyAndNotAPassword() throws {
        let command = try CommandBuilder.installAuthorizedKey(
            settings: sampleSettings(),
            publicKeyLine: samplePublicKey
        )
        #expect(command.arguments.contains("PubkeyAuthentication=no"))
        #expect(command.arguments.contains("NumberOfPasswordPrompts=1"))
        #expect(command.arguments.contains("StrictHostKeyChecking=accept-new"))
        #expect(!command.arguments.contains("BatchMode=yes"))
        #expect(command.remoteCommand.contains("grep -qxF '\(samplePublicKey)'"))
        #expect(!command.arguments.joined(separator: "\n").contains("one-time-secret"))

        #expect(throws: InputError.publicKey) {
            try CommandBuilder.installAuthorizedKey(
                settings: sampleSettings(),
                publicKeyLine: "ssh-ed25519 AAAA;rm -rf ~ wakebridge"
            )
        }
    }

    @Test func removeCommandDeletesOnlyTheValidatedKey() throws {
        var settings = sampleSettings()
        settings.sshKeyPath = "/tmp/WakeBridge/id_ed25519"
        let command = try CommandBuilder.removeAuthorizedKey(settings: settings, publicKeyLine: samplePublicKey)
        #expect(command.arguments.contains("BatchMode=yes"))
        #expect(command.arguments.contains(settings.sshKeyPath))
        #expect(command.remoteCommand.contains("grep -vxF '\(samplePublicKey)'"))
        #expect(!command.remoteCommand.contains("one-time-secret"))
        #expect(throws: InputError.publicKey) {
            try CommandBuilder.removeAuthorizedKey(
                settings: settings,
                publicKeyLine: "ssh-ed25519 AAAA' wakebridge"
            )
        }
    }

    @Test func scanStaysOnTheLocalNetworkAndKeepsAnsweredComputers() throws {
        let output = """
        2: eth0    inet 192.168.0.10/24 brd 192.168.0.255 scope global eth0
        3: tailscale0    inet 100.95.1.2/32 brd 100.95.1.2 scope global tailscale0
        4: wan    inet 10.1.2.5/16 brd 10.1.255.255 scope global wan
        """
        let ranges = LAN.scanRanges(in: LAN.parseAddresses(output))
        #expect(ranges.map(\.label) == ["192.168.0.0/24", "10.1.2.0/24"])
        #expect(!ranges[0].hosts.contains("192.168.0.10"))
        #expect(ranges[0].hosts.contains("192.168.0.102"))
        #expect(ranges[0].broadcast == "192.168.0.255")

        let neighbors = """
        192.168.0.102 dev eth0 lladdr 64:51:06:5A:09:C2 REACHABLE
        192.168.0.1 dev eth0 lladdr aa:bb:cc:dd:ee:ff STALE
        192.168.0.8 dev eth0 FAILED
        100.95.1.2 dev tailscale0 lladdr 02:00:00:00:00:01 REACHABLE
        192.168.0.9 dev eth0 lladdr ff:ff:ff:ff:ff:ff REACHABLE
        """
        let found = LAN.parseNeighbors(neighbors, ranges: ranges)
        #expect(found.map(\.ipAddress) == ["192.168.0.1", "192.168.0.102"])
        #expect(found[1].macAddress == "64:51:06:5a:09:c2")
        #expect(found[0].broadcastAddress == "192.168.0.255")

        let command = try CommandBuilder.neighborProbe(hosts: ["192.168.0.102"], settings: sampleSettings())
        #expect(command.remoteCommand.contains("ping -c 1 -W 1 192.168.0.102"))
        #expect(command.remoteCommand.hasSuffix("wait; ip neigh show"))
        #expect(throws: InputError.ipAddress) {
            try CommandBuilder.neighborProbe(hosts: ["192.168.0.102;id"], settings: sampleSettings())
        }
    }
}

private let samplePublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA wakebridge"
