import Foundation
import WakeBridgeCore

actor PhaseLog {
    private var values: [DevicePhase] = []

    func append(_ phase: DevicePhase) {
        values.append(phase)
    }

    func snapshot() -> [DevicePhase] {
        values
    }
}

final class ManualClock: @unchecked Sendable {
    private var current: Date

    init(_ date: Date) {
        current = date
    }

    func now() -> Date {
        current
    }

    func advance(_ seconds: TimeInterval) {
        current.addTimeInterval(seconds)
    }
}

actor MockSSH: SSHExecuting {
    private var results: [SSHResult]
    private var calls: [SSHCommand] = []
    private var remoteInputs: [String] = []
    private var passwordSupplied = false
    private var passwordLeaked = false

    init(_ results: [SSHResult] = []) {
        self.results = results
    }

    func run(_ command: SSHCommand) async throws -> SSHResult {
        try deliver(command)
    }

    func run(_ command: SSHCommand, password: String) async throws -> SSHResult {
        passwordSupplied = !password.isEmpty
        passwordLeaked = command.arguments.contains { $0.contains(password) }
        return try deliver(command)
    }

    func run(_ command: SSHCommand, password: String, remoteInput: String) async throws -> SSHResult {
        passwordSupplied = !password.isEmpty
        passwordLeaked = command.arguments.contains { $0.contains(password) }
        remoteInputs.append(remoteInput)
        return try deliver(command)
    }

    func recordedCalls() -> [SSHCommand] {
        calls
    }

    func recordedRemoteInputs() -> [String] {
        remoteInputs
    }

    func passwordWasSupplied() -> Bool {
        passwordSupplied
    }

    func passwordWasLeaked() -> Bool {
        passwordLeaked
    }

    private func deliver(_ command: SSHCommand) throws -> SSHResult {
        calls.append(command)
        if results.isEmpty {
            return SSHResult(exitCode: 255, stdout: "", stderr: "unexpected ssh call")
        }
        return results.removeFirst()
    }
}

func sampleDevice(
    name: String = "Office-PC",
    ip: String = "192.168.0.102",
    mac: String = "00:11:22:33:44:55",
    timeout: Int = 90
) -> Device {
    Device(
        name: name,
        macAddress: mac,
        ipAddress: ip,
        broadcastAddress: "192.168.0.255",
        timeoutSeconds: timeout
    )
}

func onlinePing() -> SSHResult {
    SSHResult(
        exitCode: 0,
        stdout: "64 bytes from 192.168.0.102: icmp_seq=1 ttl=64 time=1.2 ms\n",
        stderr: ""
    )
}

func offlinePing() -> SSHResult {
    SSHResult(
        exitCode: 1,
        stdout: "1 packets transmitted, 0 received, 100% packet loss, time 0ms\n",
        stderr: ""
    )
}

func bridgeAddresses(_ stdout: String = "") -> SSHResult {
    SSHResult(exitCode: 0, stdout: stdout, stderr: "")
}

func wakeSent() -> SSHResult {
    SSHResult(exitCode: 0, stdout: "Sending magic packet to 192.168.0.255\n", stderr: "")
}

func sshTimedOut() -> SSHResult {
    SSHResult(
        exitCode: 255,
        stdout: "",
        stderr: "ssh: connect to host bridge.example port 22: Operation timed out\n"
    )
}

func sampleSettings() -> BridgeSettings {
    BridgeSettings(host: "bridge.example", sshUser: "wake")
}

func wakeOnLanMissing() -> SSHResult {
    SSHResult(exitCode: 127, stdout: "", stderr: "bash: line 1: wakeonlan: command not found\n")
}

func engine(ssh: any SSHExecuting, clock: ManualClock) -> WakeEngine {
    WakeEngine(
        ssh: ssh,
        clock: { clock.now() },
        sleep: { seconds in clock.advance(seconds) }
    )
}

func collectWake(engine: WakeEngine, device: Device, settings: BridgeSettings = sampleSettings()) async -> [DevicePhase] {
    let log = PhaseLog()
    await engine.wake(device: device, settings: settings) { phase in
        await log.append(phase)
    }
    return await log.snapshot()
}
