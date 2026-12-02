import Testing
@testable import WakeBridgeCore

struct ValidationTests {
    @Test func acceptsRealAddresses() {
        #expect(Validation.isValidIPv4("192.168.0.102"))
        #expect(Validation.isValidIPv4("192.168.0.255"))
        #expect(Validation.isValidIPv4("10.0.0.1"))
        #expect(Validation.isValidIPv4("8.8.8.8"))
        #expect(Validation.isValidIPv4("0.0.0.0"))
        #expect(Validation.isValidIPv4("255.255.255.255"))

        #expect(Validation.normalizedMAC("00:11:22:33:44:55") == "00:11:22:33:44:55")
        #expect(Validation.normalizedMAC("AA:BB:CC:DD:EE:FF") == "aa:bb:cc:dd:ee:ff")
        #expect(Validation.normalizedMAC("AA-BB-CC-DD-EE-FF") == "aa:bb:cc:dd:ee:ff")
        #expect(Validation.isValidMAC("00:11:22:33:44:55"))
    }

    @Test func rejectsAddressesThatCouldChangeTheCommand() {
        let badIPs = [
            "192.168.0.1;id",
            "192.168.0.1 && reboot",
            "192.168.0.1$(id)",
            "192.168.0.1`id`",
            "192.168.0.1|id",
            "192.168.0.1\nid",
            "192.168.0.256",
            "192.168.00.1",
            "192.168.0.01",
            "192.168.0",
            "192.168.0.102.5",
            "::1",
            "",
            "localhost"
        ]
        for ip in badIPs {
            #expect(!Validation.isValidIPv4(ip))
            #expect(Validation.ipv4Message(ip) != nil)
        }
        #expect(!Validation.isValidIPv4("10.0.0.1 "))
        #expect(Validation.ipv4Message(" 10.0.0.1 ") == nil)

        let badMACs = [
            "00:11:22:33:44:55;reboot",
            "00:11:22:33:44:55 && id",
            "00:11:22:33:44:55$(id)",
            "001122334455",
            "00:11:22:33:44",
            "gg:11:22:33:44:55",
            "00:11:22:33:44:55\nreboot",
            "00:11-22:33:44:55",
            ""
        ]
        for mac in badMACs {
            #expect(Validation.normalizedMAC(mac) == nil)
            #expect(!Validation.isValidMAC(mac))
        }
    }

    @Test func bridgeHostAndUser() {
        #expect(Validation.isValidHost("bridge.example"))
        #expect(Validation.isValidHost("localhost"))
        #expect(Validation.isValidHost("192.168.0.10"))
        #expect(Validation.isValidUser("wake"))
        #expect(Validation.isValidUser("_svc"))

        let badHosts = [
            "bridge.example;id",
            "evil.com && id",
            "-oProxyCommand=calc",
            "host name",
            "wake@bridge",
            "",
            "bad_host"
        ]
        for host in badHosts {
            #expect(!Validation.isValidHost(host))
        }

        #expect(!Validation.isValidUser("wake;id"))
        #expect(!Validation.isValidUser("-rf"))
        #expect(!Validation.isValidUser("wake@host"))
        #expect(!Validation.isValidUser(""))
        #expect(!Validation.isValidUser("has space"))
    }

    @Test func keyPathAndDeviceFields() {
        #expect(Validation.isValidKeyPath(""))
        #expect(Validation.isValidKeyPath("/Users/example/.ssh/id_ed25519"))
        #expect(Validation.isValidKeyPath("/Users/example/My Keys/id_ed25519"))
        #expect(!Validation.isValidKeyPath("~/.ssh/id_ed25519"))
        #expect(!Validation.isValidKeyPath("-i/etc/passwd"))
        #expect(!Validation.isValidKeyPath("/tmp/key\n"))
        #expect(!Validation.isValidKeyPath("/"))

        #expect(Validation.nameMessage("Office-PC") == nil)
        #expect(Validation.nameMessage("   ") != nil)
        #expect(Validation.nameMessage("bad\nname") != nil)
        #expect(Validation.timeoutMessage(90) == nil)
        #expect(Validation.timeoutMessage(3) == nil)
        #expect(Validation.timeoutMessage(600) == nil)
        #expect(Validation.timeoutMessage(2) != nil)
        #expect(Validation.timeoutMessage(601) != nil)

        let device = Device.example()
        #expect(Validation.deviceMessage(device) == nil)
        #expect(device.ipAddress == "192.168.1.10")
        #expect(device.macAddress == "aa:bb:cc:dd:ee:ff")
        #expect(device.broadcastAddress == "192.168.0.255")
        #expect(device.timeoutSeconds == 90)
    }
}
