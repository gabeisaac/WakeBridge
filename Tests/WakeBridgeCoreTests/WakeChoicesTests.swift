import Foundation
import Testing
@testable import WakeBridgeCore

struct WakeChoicesTests {
    @Test func favoriteFallsBackToTheFirstComputer() {
        let first = sampleDevice(name: "First")
        let second = sampleDevice(name: "Second", ip: "192.168.0.103", mac: "00:11:22:33:44:55")
        #expect(WakeSelection.favorite(in: [first, second], id: nil)?.id == first.id)
        #expect(WakeSelection.favorite(in: [first, second], id: second.id)?.id == second.id)
        #expect(WakeSelection.favorite(in: [first, second], id: UUID())?.id == first.id)
    }

    @Test func wakeAllSkipsExcludedComputers() {
        var skipped = sampleDevice(name: "Skipped")
        skipped.includeInWakeAll = false
        let included = sampleDevice(name: "Included", ip: "192.168.0.103", mac: "00:11:22:33:44:55")
        let targets = WakeSelection.wakeAllTargets(in: [skipped, included])
        #expect(targets.map(\.name) == ["Included"])
    }

    @Test func askBeforeWakeAllAsksForOneComputer() {
        let office = sampleDevice(name: "Office-PC")
        var excluded = sampleDevice(name: "Skipped", ip: "192.168.0.103", mac: "aa:bb:cc:dd:ee:ff")
        excluded.includeInWakeAll = false
        let studio = sampleDevice(name: "Studio-Mac", ip: "192.168.0.104", mac: "00:11:22:33:44:66")

        let one = WakeSelection.wakeAllTargets(in: [office])
        #expect(WakeSelection.shouldConfirmWakeAll(enabled: true, targets: one))
        #expect(!WakeSelection.shouldConfirmWakeAll(enabled: false, targets: one))
        #expect(WakeSelection.wakeAllConfirmationTitle(for: one) == "Wake Office-PC?")
        #expect(WakeSelection.wakeAllConfirmationDetail(for: one) == "This sends a wake packet.")

        let two = WakeSelection.wakeAllTargets(in: [office, studio, excluded])
        #expect(two.map(\.name) == ["Office-PC", "Studio-Mac"])
        #expect(WakeSelection.shouldConfirmWakeAll(enabled: true, targets: two))
        #expect(!WakeSelection.shouldConfirmWakeAll(enabled: false, targets: two))
        #expect(WakeSelection.wakeAllConfirmationTitle(for: two) == "Wake 2 computers?")
        #expect(WakeSelection.wakeAllConfirmationDetail(for: two) == "Office-PC, Studio-Mac")

        let none = WakeSelection.wakeAllTargets(in: [excluded])
        #expect(none.isEmpty)
        #expect(!WakeSelection.shouldConfirmWakeAll(enabled: true, targets: none))
    }

    @Test func askBeforeWakeAllDefaultsOffAndRoundTrips() throws {
        let json = #"{"host":"bridge.example","user":"wake"}"#
        let settings = try JSONDecoder().decode(BridgeSettings.self, from: Data(json.utf8))
        #expect(!settings.confirmWakeAll)
        #expect(settings.rightClickWakesAll)
        var turnedOn = settings
        turnedOn.confirmWakeAll = true
        let again = try JSONDecoder().decode(BridgeSettings.self, from: JSONEncoder().encode(turnedOn))
        #expect(again.confirmWakeAll)
        #expect(again.rightClickWakesAll)
    }

    @Test func alreadyOnlineStaysQuietUnlessAsked() {
        let phase = DevicePhase.online(WakeCopy.alreadyOnline("12:00"))
        var settings = sampleSettings()
        #expect(!WakeSelection.shouldNotify(phase, settings: settings))
        settings.notifyWhenAlreadyOnline = true
        #expect(WakeSelection.shouldNotify(phase, settings: settings))
        #expect(WakeSelection.shouldNotify(.online(WakeCopy.online("12:01")), settings: sampleSettings()))
        #expect(WakeSelection.shouldNotify(.failed("No response"), settings: sampleSettings()))
        var quiet = sampleSettings()
        quiet.notifyWhenFailed = false
        #expect(!WakeSelection.shouldNotify(.failed("No response"), settings: quiet))
    }

    @Test func olderSettingsFollowTheSystemAppearance() throws {
        let json = #"{"host":"bridge.example","user":"wake"}"#
        let settings = try JSONDecoder().decode(BridgeSettings.self, from: Data(json.utf8))
        #expect(settings.appearance == .system)
    }

    @Test func olderDeviceJSONKeepsTheNewDefaults() throws {
        let json = """
        {"id":"2825381D-C226-4CBE-A47C-EEDCD9632409","name":"Office","macAddress":"aa:bb:cc:dd:ee:ff","ipAddress":"192.168.1.10","broadcastAddress":"192.168.1.255","timeoutSeconds":90}
        """
        let device = try JSONDecoder().decode(Device.self, from: Data(json.utf8))
        #expect(device.includeInWakeAll)
        #expect(!device.lockBroadcast)
        #expect(device.onlineCheck == .any)
        #expect(device.openWhenOnline.isEmpty)
        #expect(device.icon == DeviceIcon.pc.rawValue)
    }

    @Test func deviceIconRoundTripsAndUnknownSymbolsStayStored() throws {
        var device = sampleDevice()
        device.icon = DeviceIcon.laptop.rawValue
        let loaded = try JSONDecoder().decode(Device.self, from: JSONEncoder().encode(device))
        #expect(loaded.icon == "laptopcomputer")

        let unknown = #"{"name":"Office","macAddress":"aa:bb:cc:dd:ee:ff","ipAddress":"192.168.1.10","icon":"not-a-symbol"}"#
        let odd = try JSONDecoder().decode(Device.self, from: Data(unknown.utf8))
        #expect(odd.icon == "not-a-symbol")
        #expect(DeviceIcon.resolve(odd.icon) == .pc)
        #expect(DeviceIcon.resolve("") == .pc)
    }

    @Test func pingAndPortChecksNameTheProbe() throws {
        let ping = try CommandBuilder.reachability(ip: "192.168.0.102", settings: sampleSettings(), check: .ping)
        #expect(ping.remoteCommand.contains("ping -c 1 -W 2 192.168.0.102"))
        #expect(!ping.remoteCommand.contains("3389"))

        let port = try CommandBuilder.reachability(ip: "192.168.0.102", settings: sampleSettings(), check: .port(5900))
        #expect(port.remoteCommand.contains("/192.168.0.102/5900"))
        #expect(!port.remoteCommand.contains("ping"))
    }

    @Test func packetCountAndPortChangeTheCommand() throws {
        var settings = sampleSettings()
        settings.wakePacketCount = 1
        let one = try CommandBuilder.wakeBurst(mac: "aa:bb:cc:dd:ee:ff", broadcast: "192.168.0.255", settings: settings)
        #expect(!one.remoteCommand.contains("sleep 1"))

        settings.sshPort = 2222
        settings.connectTimeoutSeconds = 12
        let remote = try CommandBuilder.echo(settings: settings)
        #expect(remote.arguments.contains("-p"))
        #expect(remote.arguments.contains("2222"))
        #expect(remote.arguments.contains("ConnectTimeout=12"))

        let forgotten = try CommandBuilder.forgetKnownHost(settings: settings)
        #expect(forgotten.arguments == ["-R", "[bridge.example]:2222"])
    }

    @Test func importRefusesAPrivateKeyAndSkipsADuplicateMAC() throws {
        let key = #"{"devices":[],"host":"bridge.example","user":"wake","pem":"-----BEGIN OPENSSH PRIVATE KEY-----\n"}"#
        #expect(throws: PortableCopyError.containsKey) {
            try PortableTransfer.load(Data(key.utf8))
        }

        let existing = sampleDevice()
        var extra = sampleDevice(name: "Other", ip: "192.168.0.103", mac: "aa:bb:cc:dd:ee:ff")
        extra.openWhenOnline = "vnc://192.168.0.103"
        var settings = sampleSettings()
        settings.sshKeyPath = "/Users/me/.ssh/wakebridge"
        let state = PersistedState(devices: [existing], settings: settings)
        let copy = PortableCopy(devices: [existing, extra], host: "other.example", user: "root")
        let added = PortableTransfer.apply(copy, to: state, mode: .add)
        #expect(added.devices.count == 2)
        #expect(added.settings.sshKeyPath == "/Users/me/.ssh/wakebridge")
        #expect(added.settings.host == "other.example")
        #expect(added.settings.sshUser == "root")

        let replaced = PortableTransfer.apply(copy, to: state, mode: .replace)
        #expect(replaced.devices.count == 2)
        #expect(replaced.settings.sshKeyPath == settings.sshKeyPath)
    }

    @Test func openLinkAcceptsTheAllowedSchemes() {
        #expect(OpenLink.url("vnc://192.168.0.102") != nil)
        #expect(OpenLink.url("https://office.local") != nil)
        #expect(OpenLink.url("") == nil)
        #expect(OpenLink.url("file:///tmp/secret") == nil)
        #expect(OpenLink.message("not a link") != nil)
    }

    @Test func aSavedBridgeBecomesTheFirstBridge() {
        var settings = sampleSettings()
        settings.sshKeyPath = "/tmp/id_ed25519"
        let device = sampleDevice()
        let adopted = BridgeList.adopt(devices: [device], bridges: [], settings: settings)
        #expect(adopted.changed)
        #expect(adopted.bridges.count == 1)
        #expect(adopted.bridges[0].host == "bridge.example")
        #expect(adopted.bridges[0].sshUser == "wake")
        #expect(adopted.bridges[0].sshKeyPath == "/tmp/id_ed25519")
        #expect(adopted.devices[0].bridgeID == adopted.bridges[0].id)
        let again = BridgeList.adopt(devices: adopted.devices, bridges: adopted.bridges, settings: settings)
        #expect(!again.changed)
    }

    @Test func theMenuBarStaysQuietWhenAComputerIsOffline() {
        #expect(!MenuBarAttention.showsFailure(enabled: false, anyComputerFailed: true))
        #expect(MenuBarAttention.showsFailure(enabled: true, anyComputerFailed: true))
        #expect(!MenuBarAttention.showsFailure(enabled: true, anyComputerFailed: false))
        #expect(!BridgeSettings().showOfflineInMenuBar)
    }

    @Test func theSameBridgeCannotBeAddedTwice() {
        let home = Bridge(name: "Home", host: "bridge.example", sshUser: "wake", sshPort: 22)
        let copy = Bridge(name: "Office", host: "Bridge.Example", sshUser: "wake", sshPort: 22)
        #expect(BridgeList.isDuplicate(copy, in: [home]))
        let otherPort = Bridge(host: "bridge.example", sshUser: "wake", sshPort: 2222)
        #expect(!BridgeList.isDuplicate(otherPort, in: [home]))
        #expect(BridgeList.showsChooser([home, otherPort]))
        #expect(!BridgeList.showsChooser([home]))
    }

    @Test func removingABridgeNamesItsComputers() {
        #expect(BridgeList.removalTitle(name: "Home", computers: 0) == "Remove Home?")
        #expect(BridgeList.removalTitle(name: "Home", computers: 1) == "Remove Home and its computer?")
        #expect(BridgeList.removalTitle(name: "Home", computers: 3) == "Remove Home and its 3 computers?")
    }

    @Test func lockedBroadcastIsLeftAlone() async {
        let listing = "2: eth0    inet 192.168.0.10/24 brd 192.168.0.200 scope global eth0\n"
        let ssh = MockSSH([offlinePing(), bridgeAddresses(listing), wakeSent(), onlinePing()])
        var device = sampleDevice()
        device.broadcastAddress = "10.0.0.255"
        device.lockBroadcast = true
        let clock = ManualClock(Date(timeIntervalSince1970: 1_700_000_000))
        let log = BroadcastLog()
        await engine(ssh: ssh, clock: clock).wake(device: device, settings: sampleSettings()) { _ in
        } onBroadcast: { value in
            await log.append(value)
        }
        let calls = await ssh.recordedCalls()
        #expect(calls[2].remoteCommand.contains("wakeonlan -i 10.0.0.255"))
        #expect(await log.values.isEmpty)
    }
}

private actor BroadcastLog {
    var values: [String] = []
    func append(_ value: String) { values.append(value) }
}
