import Foundation
import Testing
@testable import WakeBridgeCore

struct WakeEngineTests {
    private let fixed = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func alreadyOnlineSkipsTheMagicPacket() async {
        let ssh = MockSSH([onlinePing()])
        let clock = ManualClock(fixed)
        let phases = await collectWake(engine: engine(ssh: ssh, clock: clock), device: sampleDevice())

        #expect(
            phases == [
                .working(WakeCopy.checking),
                .online(WakeCopy.alreadyOnline(WakeCopy.timeString(fixed)))
            ]
        )
        let calls = await ssh.recordedCalls()
        #expect(calls.count == 1)
        #expect(calls[0].remoteCommand.contains("ping -c 1 -W 2 192.168.0.102"))
        #expect(calls[0].remoteCommand.contains("/3389"))
    }

    @Test func wakesAndTurnsGreenOnTheSecondPoll() async {
        let ssh = MockSSH([offlinePing(), bridgeAddresses(), wakeSent(), offlinePing(), onlinePing()])
        let clock = ManualClock(fixed)
        let phases = await collectWake(engine: engine(ssh: ssh, clock: clock), device: sampleDevice(timeout: 90))

        let onlineAt = clock.now()
        #expect(
            phases == [
                .working(WakeCopy.checking),
                .working(WakeCopy.sending),
                .working(WakeCopy.waiting("Office-PC")),
                .online(WakeCopy.online(WakeCopy.timeString(onlineAt)))
            ]
        )
        let calls = await ssh.recordedCalls()
        #expect(calls[0].remoteCommand.contains("ping -c 1 -W 2 192.168.0.102"))
        #expect(calls[1].remoteCommand == "ip -o -4 addr show")
        #expect(calls[2].remoteCommand.contains("sleep 1"))
        #expect(calls[2].remoteCommand.contains("wakeonlan -i 192.168.0.255 00:11:22:33:44:55"))
        #expect(calls.count == 5)
        #expect(calls.last?.remoteCommand.contains("ping -c 1") == true)
    }

    @Test func timeoutGoesRedWithoutAnotherPing() async {
        let ssh = MockSSH([offlinePing(), bridgeAddresses(), wakeSent(), offlinePing(), offlinePing()])
        let clock = ManualClock(fixed)
        let phases = await collectWake(engine: engine(ssh: ssh, clock: clock), device: sampleDevice(timeout: 6))

        #expect(phases.last == .failed(LAN.failureMessage(deviceIP: "192.168.0.102", interfaces: [], seconds: 6)))
        #expect(phases.filter(\.isWorking).count == 3)
        #expect(await ssh.recordedCalls().count == 5)
        #expect(phases.allSatisfy { !$0.isOnline })
    }

    @Test func sshFailureOnTheFirstCheckGoesRed() async {
        let ssh = MockSSH([sshTimedOut()])
        let phases = await collectWake(
            engine: engine(ssh: ssh, clock: ManualClock(fixed)),
            device: sampleDevice()
        )
        #expect(phases == [
            .working(WakeCopy.checking),
            .failed(SSHFailureFormatting.bridgeUnreachable)
        ])
        #expect(await ssh.recordedCalls().count == 1)
    }

    @Test func missingWakeOnLanGoesRed() async {
        let ssh = MockSSH([offlinePing(), bridgeAddresses(), wakeOnLanMissing()])
        let phases = await collectWake(
            engine: engine(ssh: ssh, clock: ManualClock(fixed)),
            device: sampleDevice()
        )
        let calls = await ssh.recordedCalls()
        #expect(phases.last == .failed(WakeCopy.wakeOnLanMissing))
        #expect(calls.count == 3)
        #expect(calls[2].remoteCommand.contains("wakeonlan "))
    }

    @Test func permissionDeniedAndUnknownHostKey() async {
        let denied = MockSSH([
            SSHResult(exitCode: 255, stdout: "", stderr: "wake@bridge.example: Permission denied (publickey).\n")
        ])
        let deniedPhases = await collectWake(
            engine: engine(ssh: denied, clock: ManualClock(fixed)),
            device: sampleDevice()
        )
        #expect(deniedPhases.last == .failed(SSHFailureFormatting.permissionDenied))

        let hostKey = MockSSH([
            SSHResult(exitCode: 255, stdout: "", stderr: "Host key verification failed.\n")
        ])
        let hostPhases = await collectWake(
            engine: engine(ssh: hostKey, clock: ManualClock(fixed)),
            device: sampleDevice()
        )
        #expect(hostPhases.last == .failed(SSHFailureFormatting.unknownHostKey))

        let changed = MockSSH([
            SSHResult(
                exitCode: 255,
                stdout: "",
                stderr: "WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!\nHost key verification failed.\n"
            )
        ])
        let changedPhases = await collectWake(
            engine: engine(ssh: changed, clock: ManualClock(fixed)),
            device: sampleDevice()
        )
        #expect(changedPhases.last == .failed(SSHFailureFormatting.hostKeyChanged))
    }

    @Test func trustHostRecordsTheKeyThenChecksWakeOnLan() async {
        let ssh = MockSSH([
            SSHResult(exitCode: 0, stdout: "ok\n", stderr: ""),
            SSHResult(exitCode: 0, stdout: "ok\n", stderr: ""),
            SSHResult(exitCode: 0, stdout: "/usr/bin/wakeonlan\n", stderr: "")
        ])
        let report = await engine(ssh: ssh, clock: ManualClock(fixed))
            .trustHost(settings: sampleSettings(), replaceExisting: false)
        let calls = await ssh.recordedCalls()
        #expect(report.succeeded)
        #expect(calls[0].arguments.contains("StrictHostKeyChecking=accept-new"))
        #expect(calls[1].remoteCommand == "echo ok")
        #expect(!calls[1].arguments.contains("StrictHostKeyChecking=accept-new"))
        #expect(calls[2].remoteCommand == "command -v wakeonlan")
    }

    @Test func passwordInstallsAKeyWithoutKeepingThePassword() async {
        let publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA wakebridge"
        let privateKey = "/tmp/WakeBridge/id_ed25519"
        let ssh = MockSSH([
            SSHResult(exitCode: 0, stdout: "", stderr: ""),
            SSHResult(exitCode: 0, stdout: "ok\n", stderr: ""),
            SSHResult(exitCode: 0, stdout: "/usr/bin/wakeonlan\n", stderr: "")
        ])
        let report = await engine(ssh: ssh, clock: ManualClock(fixed)).installKeyLogin(
            settings: sampleSettings(),
            privateKeyPath: privateKey,
            publicKeyLine: publicKey,
            password: "one-time-secret"
        )
        let calls = await ssh.recordedCalls()
        #expect(report.succeeded)
        #expect(report.message == "Key login is set up. The password was not saved.")
        #expect(report.installedKeyPath == privateKey)
        let supplied = await ssh.passwordWasSupplied()
        let leaked = await ssh.passwordWasLeaked()
        #expect(supplied)
        #expect(!leaked)
        #expect(calls[0].arguments.contains("PubkeyAuthentication=no"))
        #expect(calls[0].remoteCommand.contains(publicKey))
        #expect(calls[1].arguments.contains("IdentitiesOnly=yes"))
        #expect(calls[1].arguments.contains(privateKey))
        #expect(calls.count == 3)
        #expect(await ssh.recordedRemoteInputs().isEmpty)

        let rejected = MockSSH([
            SSHResult(exitCode: 255, stdout: "", stderr: "Permission denied (password).\n")
        ])
        let failure = await engine(ssh: rejected, clock: ManualClock(fixed)).installKeyLogin(
            settings: sampleSettings(),
            privateKeyPath: privateKey,
            publicKeyLine: publicKey,
            password: "wrong-secret"
        )
        #expect(!failure.succeeded)
        #expect(failure.message == "The bridge rejected that password.")
        #expect(failure.installedKeyPath == nil)
        let rejectedLeaked = await rejected.passwordWasLeaked()
        #expect(!rejectedLeaked)
    }

    @Test func firstSetupInstallsWakeOnLanWhenItIsMissing() async {
        let publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA wakebridge"
        let privateKey = "/tmp/WakeBridge/id_ed25519"
        let password = "one-time-secret"
        let ssh = MockSSH([
            SSHResult(exitCode: 0, stdout: "", stderr: ""),
            SSHResult(exitCode: 0, stdout: "ok\n", stderr: ""),
            SSHResult(exitCode: 1, stdout: "", stderr: ""),
            SSHResult(exitCode: 0, stdout: "/usr/bin/wakeonlan\n", stderr: "")
        ])
        let report = await engine(ssh: ssh, clock: ManualClock(fixed)).installKeyLogin(
            settings: sampleSettings(),
            privateKeyPath: privateKey,
            publicKeyLine: publicKey,
            password: password
        )
        let calls = await ssh.recordedCalls()
        #expect(report.succeeded)
        #expect(report.message == "Key login is set up. wakeonlan was installed on the bridge. The password was not saved.")
        #expect(report.installedKeyPath == privateKey)
        #expect(calls.count == 4)
        #expect(calls[3].remoteCommand == CommandBuilder.wakeOnLanInstallCommand)
        #expect(calls[3].remoteCommand.contains("sudo -S -p \"\""))
        #expect(!calls[3].arguments.contains { $0.contains(password) })
        #expect(await ssh.recordedRemoteInputs() == [password + "\n"])
        #expect(await ssh.passwordWasLeaked() == false)

        let noApt = MockSSH([
            SSHResult(exitCode: 0, stdout: "", stderr: ""),
            SSHResult(exitCode: 0, stdout: "ok\n", stderr: ""),
            SSHResult(exitCode: 1, stdout: "", stderr: ""),
            SSHResult(exitCode: 2, stdout: "", stderr: "no-apt\n")
        ])
        let missingApt = await engine(ssh: noApt, clock: ManualClock(fixed)).installKeyLogin(
            settings: sampleSettings(),
            privateKeyPath: privateKey,
            publicKeyLine: publicKey,
            password: password
        )
        #expect(!missingApt.succeeded)
        #expect(missingApt.installedKeyPath == privateKey)
        #expect(missingApt.message == WakeEngine.noAptWakeOnLan)
        #expect(!missingApt.message.contains(password))

        let refused = MockSSH([
            SSHResult(exitCode: 0, stdout: "", stderr: ""),
            SSHResult(exitCode: 0, stdout: "ok\n", stderr: ""),
            SSHResult(exitCode: 1, stdout: "", stderr: ""),
            SSHResult(exitCode: 1, stdout: password + "\n", stderr: "sudo: a password is required\n")
        ])
        let failedInstall = await engine(ssh: refused, clock: ManualClock(fixed)).installKeyLogin(
            settings: sampleSettings(),
            privateKeyPath: privateKey,
            publicKeyLine: publicKey,
            password: password
        )
        #expect(!failedInstall.succeeded)
        #expect(failedInstall.installedKeyPath == privateKey)
        #expect(failedInstall.message == WakeEngine.couldNotInstallWakeOnLan)
        #expect(!failedInstall.message.contains(password))
    }

    @Test func connectTriesTheInstallAgainAfterItFails() async {
        let publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA wakebridge"
        let privateKey = "/tmp/WakeBridge/id_ed25519"
        let password = "one-time-secret"
        let ssh = MockSSH([
            SSHResult(exitCode: 0, stdout: "", stderr: ""),
            SSHResult(exitCode: 0, stdout: "ok\n", stderr: ""),
            SSHResult(exitCode: 1, stdout: "", stderr: ""),
            SSHResult(exitCode: 1, stdout: "", stderr: "sudo: a password is required\n"),
            SSHResult(exitCode: 0, stdout: "", stderr: ""),
            SSHResult(exitCode: 0, stdout: "ok\n", stderr: ""),
            SSHResult(exitCode: 1, stdout: "", stderr: ""),
            SSHResult(exitCode: 0, stdout: "/usr/bin/wakeonlan\n", stderr: "")
        ])
        let wake = engine(ssh: ssh, clock: ManualClock(fixed))
        let first = await wake.installKeyLogin(
            settings: sampleSettings(),
            privateKeyPath: privateKey,
            publicKeyLine: publicKey,
            password: password
        )
        #expect(!first.succeeded)
        #expect(first.message == WakeEngine.couldNotInstallWakeOnLan)
        #expect(first.installedKeyPath == privateKey)

        let second = await wake.installKeyLogin(
            settings: sampleSettings(),
            privateKeyPath: privateKey,
            publicKeyLine: publicKey,
            password: password
        )
        #expect(second.succeeded)
        #expect(second.message == "Key login is set up. wakeonlan was installed on the bridge. The password was not saved.")
        let installs = await ssh.recordedCalls().filter { $0.remoteCommand == CommandBuilder.wakeOnLanInstallCommand }
        #expect(installs.count == 2)
        #expect(await ssh.passwordWasLeaked() == false)
    }

    @Test func managedKeyIsCreatedOnceAndStaysPrivate() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WakeBridge-key-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let created = try ManagedKey.loadOrCreate(in: directory)
        let again = try ManagedKey.loadOrCreate(in: directory)
        #expect(created.privateKeyPath == again.privateKeyPath)
        #expect(created.publicKeyLine == again.publicKeyLine)
        #expect(created.publicKeyLine.hasPrefix("ssh-ed25519 "))
        #expect(created.publicKeyLine.hasSuffix(" wakebridge"))
        let attributes = try FileManager.default.attributesOfItem(atPath: created.privateKeyPath)
        let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect(mode & 0o777 == 0o600)
    }

    @Test func pollFailureStopsInsteadOfWaitingOutTheTimeout() async {
        let ssh = MockSSH([offlinePing(), bridgeAddresses(), wakeSent(), sshTimedOut()])
        let phases = await collectWake(
            engine: engine(ssh: ssh, clock: ManualClock(fixed)),
            device: sampleDevice(timeout: 90)
        )
        #expect(phases.last == .failed(SSHFailureFormatting.bridgeUnreachable))
        #expect(await ssh.recordedCalls().count == 4)
    }

    @Test func invalidDeviceNeverCallsSSH() async {
        var device = sampleDevice()
        device.ipAddress = "192.168.0.102;id"
        let ssh = MockSSH([onlinePing()])
        let phases = await collectWake(engine: engine(ssh: ssh, clock: ManualClock(fixed)), device: device)
        #expect(phases == [.failed(InputError.ipAddress.description)])
        #expect(await ssh.recordedCalls().isEmpty)
    }

    @Test func unreachableBridgeSettingsNeverCallsSSH() async {
        var settings = sampleSettings()
        settings.host = "bridge.example;id"
        let ssh = MockSSH([onlinePing()])
        let phases = await collectWake(
            engine: engine(ssh: ssh, clock: ManualClock(fixed)),
            device: sampleDevice(),
            settings: settings
        )
        #expect(phases == [.failed(InputError.host.description)])
        #expect(await ssh.recordedCalls().isEmpty)
    }

    @Test func refreshDoesNotWakeOrShowWorking() async {
        let ssh = MockSSH([offlinePing()])
        let wake = engine(ssh: ssh, clock: ManualClock(fixed))
        let phase = await wake.refresh(device: sampleDevice(), settings: sampleSettings())
        guard case .failed(let message) = phase else {
            Issue.record("Expected offline, got \(phase)")
            return
        }
        let calls = await ssh.recordedCalls()
        #expect(message.hasPrefix("Offline "))
        #expect(calls.count == 1)
        #expect(calls[0].remoteCommand.contains("ping -c 1 -W 2 192.168.0.102"))
    }

    @Test func couldNotRunSSH() async {
        let ssh = ThrowingSSH()
        let phases = await collectWake(engine: engine(ssh: ssh, clock: ManualClock(fixed)), device: sampleDevice())
        #expect(phases.last == .failed(WakeCopy.couldNotRunSSH))
    }

    @Test func connectionCheckReportsWakeOnLan() async {
        let ready = MockSSH([
            SSHResult(exitCode: 0, stdout: "ok\n", stderr: ""),
            SSHResult(exitCode: 0, stdout: "/usr/bin/wakeonlan\n", stderr: "")
        ])
        let readyEngine = WakeEngine(ssh: ready, clock: { fixed }, sleep: { _ in })
        let success = await readyEngine.testConnection(settings: sampleSettings())
        #expect(success.succeeded)
        #expect(success.message == "Connected. The bridge can send wake packets.")
        #expect(await ready.recordedCalls().map(\.remoteCommand) == ["echo ok", "command -v wakeonlan"])

        let missing = MockSSH([
            SSHResult(exitCode: 0, stdout: "ok\n", stderr: ""),
            SSHResult(exitCode: 1, stdout: "", stderr: "")
        ])
        let missingEngine = WakeEngine(ssh: missing, clock: { fixed }, sleep: { _ in })
        let report = await missingEngine.testConnection(settings: sampleSettings())
        #expect(!report.succeeded)
        #expect(report.message == WakeEngine.missingWakeOnLan)

        let down = MockSSH([sshTimedOut()])
        let downEngine = WakeEngine(ssh: down, clock: { fixed }, sleep: { _ in })
        let failure = await downEngine.testConnection(settings: sampleSettings())
        #expect(failure.message == SSHFailureFormatting.bridgeUnreachable)
    }

    @Test func twoWakesRunAtOnce() async {
        let ssh = OverlapSSH()
        let wake = WakeEngine(ssh: ssh, clock: { self.fixed }, sleep: { _ in })
        let pc = sampleDevice(ip: "192.168.0.102")
        let other = sampleDevice(name: "NAS", ip: "192.168.0.103", mac: "00:11:22:33:44:55")

        async let pcPhases = collectWake(engine: wake, device: pc)
        async let otherPhases = collectWake(engine: wake, device: other)
        let (pcResult, otherResult) = await (pcPhases, otherPhases)

        #expect(pcResult.last == .online(WakeCopy.alreadyOnline(WakeCopy.timeString(fixed))))
        #expect(otherResult.last == .failed(SSHFailureFormatting.bridgeUnreachable))
        let calls = await ssh.recordedCalls()
        #expect(calls.allSatisfy { $0.remoteCommand.contains("ping -c 1") })
        #expect(calls.count == 2)
    }

    @Test func discoveredBroadcastReplacesTheDefaultOnly() async {
        let listing = "2: eth0    inet 192.168.0.10/24 brd 192.168.0.200 scope global eth0\n"
        let ssh = MockSSH([offlinePing(), bridgeAddresses(listing), wakeSent(), onlinePing()])
        let phases = await collectWake(engine: engine(ssh: ssh, clock: ManualClock(fixed)), device: sampleDevice())
        let calls = await ssh.recordedCalls()
        #expect(phases.last?.isOnline == true)
        #expect(calls[2].remoteCommand.contains("wakeonlan -i 192.168.0.200 00:11:22:33:44:55"))

        let custom = MockSSH([offlinePing(), bridgeAddresses(listing), wakeSent(), onlinePing()])
        var changed = sampleDevice()
        changed.broadcastAddress = "10.0.0.255"
        _ = await collectWake(engine: engine(ssh: custom, clock: ManualClock(fixed)), device: changed)
        let customCalls = await custom.recordedCalls()
        #expect(customCalls[2].remoteCommand.contains("wakeonlan -i 10.0.0.255 00:11:22:33:44:55"))
        #expect(!customCalls[2].remoteCommand.contains("192.168.0.200"))

        let lockedSSH = MockSSH([offlinePing(), bridgeAddresses(listing), wakeSent(), onlinePing()])
        var locked = sampleDevice()
        locked.lockBroadcast = true
        _ = await collectWake(engine: engine(ssh: lockedSSH, clock: ManualClock(fixed)), device: locked)
        let lockedCalls = await lockedSSH.recordedCalls()
        #expect(lockedCalls[2].remoteCommand.contains("wakeonlan -i 192.168.0.255 00:11:22:33:44:55"))
    }

    @Test func removeLoginKeyRemovesThePublicKeyThenForgetsTheHost() async {
        let key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA wakebridge"
        var settings = sampleSettings()
        settings.sshKeyPath = "/tmp/WakeBridge/id_ed25519"
        let ssh = MockSSH([
            SSHResult(exitCode: 0, stdout: "", stderr: ""),
            SSHResult(exitCode: 0, stdout: "", stderr: "")
        ])
        let report = await engine(ssh: ssh, clock: ManualClock(fixed)).removeLoginKey(
            settings: settings,
            publicKeyLine: key
        )
        let calls = await ssh.recordedCalls()
        #expect(report.succeeded)
        #expect(report.message == "The login key was removed from the bridge.")
        #expect(calls[0].remoteCommand.contains("grep -vxF '\(key)'"))
        #expect(calls[0].arguments.contains(settings.sshKeyPath))
        #expect(calls[1].launchPath.hasSuffix("ssh-keygen"))
        #expect(calls[1].arguments.contains("-R"))

        let refused = MockSSH([
            SSHResult(exitCode: 255, stdout: "", stderr: "Permission denied (publickey).\n")
        ])
        let failure = await engine(ssh: refused, clock: ManualClock(fixed)).removeLoginKey(
            settings: settings,
            publicKeyLine: key
        )
        #expect(!failure.succeeded)
        #expect(await refused.recordedCalls().count == 1)
    }

    @Test func timeoutNamesADifferentSubnet() async {
        let listing = "2: eth0    inet 10.0.0.5/24 brd 10.0.0.255 scope global eth0\n"
        let ssh = MockSSH([
            offlinePing(),
            bridgeAddresses(listing),
            wakeSent(),
            offlinePing(),
            offlinePing()
        ])
        let phases = await collectWake(
            engine: engine(ssh: ssh, clock: ManualClock(fixed)),
            device: sampleDevice(timeout: 6)
        )
        #expect(phases.last?.detail.contains("10.0.0.5/24") == true)
        #expect(phases.last?.detail.contains("192.168.0.102") == true)
    }
}

private final class ThrowingSSH: SSHExecuting, @unchecked Sendable {
    func run(_ command: SSHCommand) async throws -> SSHResult {
        throw CocoaError(.fileNoSuchFile)
    }

    func run(_ command: SSHCommand, password: String) async throws -> SSHResult {
        try await run(command)
    }

    func run(_ command: SSHCommand, password: String, remoteInput: String) async throws -> SSHResult {
        try await run(command)
    }
}

private actor ArrivalCounter {
    private var count = 0

    func increment() -> Int {
        count += 1
        return count
    }

    func value() -> Int {
        count
    }
}

private actor CallLog {
    private var calls: [SSHCommand] = []

    func append(_ command: SSHCommand) {
        calls.append(command)
    }

    func snapshot() -> [SSHCommand] {
        calls
    }
}

private final class OverlapSSH: SSHExecuting, @unchecked Sendable {
    private let arrival = ArrivalCounter()
    private let log = CallLog()

    func run(_ command: SSHCommand) async throws -> SSHResult {
        try await perform(command)
    }

    func run(_ command: SSHCommand, password: String) async throws -> SSHResult {
        try await perform(command)
    }

    func run(_ command: SSHCommand, password: String, remoteInput: String) async throws -> SSHResult {
        try await perform(command)
    }

    private func perform(_ command: SSHCommand) async throws -> SSHResult {
        await log.append(command)

        let seen = await arrival.increment()
        if seen == 1 {
            let started = Date()
            while await arrival.value() < 2 {
                if Date().timeIntervalSince(started) > 2 {
                    return SSHResult(exitCode: 255, stdout: "", stderr: "wakes did not overlap")
                }
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
        }

        if command.remoteCommand.contains("192.168.0.102") {
            return onlinePing()
        }
        return sshTimedOut()
    }

    func recordedCalls() async -> [SSHCommand] {
        await log.snapshot()
    }
}
