import Foundation

public struct ConnectionReport: Equatable, Sendable {
    public var succeeded: Bool
    public var message: String
    /// Set when a one-time password login installed the key, even if a later check reports a warning.
    public var installedKeyPath: String?

    public init(succeeded: Bool, message: String, installedKeyPath: String? = nil) {
        self.succeeded = succeeded
        self.message = message
        self.installedKeyPath = installedKeyPath
    }
}

enum ProbeResult: Equatable {
    case online
    case offline
    case failed(String)
}

enum PacketResult: Equatable {
    case sent
    case failed(String)
}

/// Wake and status checks. SSH is injected so tests can drive the state machine.
public final class WakeEngine: @unchecked Sendable {
    private let ssh: any SSHExecuting
    private let clock: @Sendable () -> Date
    private let sleep: @Sendable (TimeInterval) async -> Void

    public init(
        ssh: any SSHExecuting,
        clock: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (TimeInterval) async -> Void = { seconds in
            let nanoseconds = UInt64((seconds * 1_000_000_000).rounded())
            try? await Task.sleep(nanoseconds: nanoseconds)
        }
    ) {
        self.ssh = ssh
        self.clock = clock
        self.sleep = sleep
    }

    public func wake(
        device: Device,
        settings: BridgeSettings,
        onUpdate: @escaping @Sendable (DevicePhase) async -> Void,
        onBroadcast: @escaping @Sendable (String) async -> Void = { _ in }
    ) async {
        if await reportSetupFailure(device: device, settings: settings, onUpdate: onUpdate) {
            return
        }

        var device = device
        guard await publish(.working(WakeCopy.checking), onUpdate) else { return }

        switch await probe(device: device, settings: settings) {
        case .online:
            _ = await publish(.online(WakeCopy.alreadyOnline(timeString())), onUpdate)
            return
        case .failed(let message):
            _ = await publish(.failed(message), onUpdate)
            return
        case .offline:
            break
        }

        let interfaces = await interfaceListing(settings: settings)
        if !device.lockBroadcast,
           let broadcast = LAN.matching(interfaces, deviceIP: device.ipAddress)?.broadcast,
           broadcast != device.broadcastAddress {
            device.broadcastAddress = broadcast
            await onBroadcast(broadcast)
        }

        guard await publish(.working(WakeCopy.sending), onUpdate) else { return }

        switch await sendMagicPacket(device: device, settings: settings) {
        case .failed(let message):
            _ = await publish(.failed(message), onUpdate)
            return
        case .sent:
            break
        }

        guard await publish(.working(WakeCopy.waiting(device.name)), onUpdate) else { return }

        let deadline = clock().addingTimeInterval(TimeInterval(device.timeoutSeconds))
        while clock() < deadline {
            let remaining = deadline.timeIntervalSince(clock())
            if remaining <= 0 { break }
            if Task.isCancelled { return }
            await sleep(min(Self.pollInterval, remaining))
            if Task.isCancelled { return }

            switch await probe(device: device, settings: settings) {
            case .online:
                _ = await publish(.online(WakeCopy.online(timeString())), onUpdate)
                return
            case .failed(let message):
                _ = await publish(.failed(message), onUpdate)
                return
            case .offline:
                continue
            }
        }

        let message = LAN.failureMessage(
            deviceIP: device.ipAddress,
            interfaces: interfaces,
            seconds: device.timeoutSeconds,
            check: device.onlineCheck
        )
        _ = await publish(.failed(message), onUpdate)
    }

    /// Asks whether the computer is online. Does not send a magic packet.
    public func refresh(device: Device, settings: BridgeSettings) async -> DevicePhase {
        if let message = Validation.settingsMessage(settings) ?? Validation.deviceMessage(device) {
            return .failed(message)
        }
        switch await probe(device: device, settings: settings) {
        case .online:
            return .online(WakeCopy.online(timeString()))
        case .offline:
            return .failed(WakeCopy.offline(timeString()))
        case .failed(let message):
            return .failed(message)
        }
    }

    /// Records the bridge host key in `known_hosts`. Pass `replaceExisting` when the saved key is wrong.
    public func trustHost(settings: BridgeSettings, replaceExisting: Bool) async -> ConnectionReport {
        if let message = Validation.settingsMessage(settings) {
            return ConnectionReport(succeeded: false, message: message)
        }
        if replaceExisting {
            do {
                let command = try CommandBuilder.forgetKnownHost(settings: settings)
                _ = try await ssh.run(command)
            } catch {
                return ConnectionReport(succeeded: false, message: WakeCopy.couldNotRunSSH)
            }
        }
        do {
            let command = try CommandBuilder.echoTrustingNewHost(settings: settings)
            let result = try await ssh.run(command)
            guard result.exitCode == 0, result.stdout.contains("ok") else {
                return ConnectionReport(
                    succeeded: false,
                    message: explained(SSHFailureFormatting.message(for: result), result, settings)
                )
            }
        } catch let error as InputError {
            return ConnectionReport(succeeded: false, message: error.description)
        } catch {
            return ConnectionReport(succeeded: false, message: WakeCopy.couldNotRunSSH)
        }
        return await testConnection(settings: settings)
    }

    /// Signs in once with a password, installs `publicKeyLine`, and does not retain the password.
    public func installKeyLogin(
        settings: BridgeSettings,
        privateKeyPath: String,
        publicKeyLine: String,
        password: String
    ) async -> ConnectionReport {
        if password.isEmpty {
            return ConnectionReport(succeeded: false, message: "Enter the SSH password.")
        }
        if password.contains(where: \.isNewline) {
            return ConnectionReport(succeeded: false, message: "The password cannot contain a line break.")
        }
        if let message = Validation.settingsMessage(settings) {
            return ConnectionReport(succeeded: false, message: message)
        }
        guard Validation.isValidKeyPath(privateKeyPath), !privateKeyPath.isEmpty else {
            return ConnectionReport(succeeded: false, message: InputError.sshKeyPath.description)
        }

        let installResult: SSHResult
        do {
            let command = try CommandBuilder.installAuthorizedKey(
                settings: settings,
                publicKeyLine: publicKeyLine
            )
            installResult = try await ssh.run(command, password: password)
        } catch let error as InputError {
            return ConnectionReport(succeeded: false, message: error.description)
        } catch {
            return ConnectionReport(succeeded: false, message: WakeCopy.couldNotRunSSH)
        }

        guard installResult.exitCode == 0 else {
            let message = SSHFailureFormatting.message(for: installResult)
            if message == SSHFailureFormatting.permissionDenied {
                return ConnectionReport(
                    succeeded: false,
                    message: explained("The bridge rejected that password.", installResult, settings)
                )
            }
            return ConnectionReport(succeeded: false, message: explained(message, installResult, settings))
        }

        var keyed = settings
        keyed.sshKeyPath = privateKeyPath
        let check = await testConnection(settings: keyed)
        if check.succeeded {
            return ConnectionReport(
                succeeded: true,
                message: "Key login is set up. The password was not saved.",
                installedKeyPath: privateKeyPath
            )
        }
        return ConnectionReport(
            succeeded: check.succeeded,
            message: check.message,
            installedKeyPath: privateKeyPath
        )
    }

    public func testConnection(settings: BridgeSettings) async -> ConnectionReport {
        if let message = Validation.settingsMessage(settings) {
            return ConnectionReport(succeeded: false, message: message)
        }

        let echoResult: SSHResult
        do {
            let command = try CommandBuilder.echo(settings: settings)
            echoResult = try await ssh.run(command)
        } catch let error as InputError {
            return ConnectionReport(succeeded: false, message: error.description)
        } catch {
            return ConnectionReport(succeeded: false, message: WakeCopy.couldNotRunSSH)
        }

        guard echoResult.exitCode == 0, echoResult.stdout.contains("ok") else {
            return ConnectionReport(
                succeeded: false,
                message: explained(SSHFailureFormatting.message(for: echoResult), echoResult, settings)
            )
        }

        let whichResult: SSHResult
        do {
            let command = try CommandBuilder.whichWakeOnLan(settings: settings)
            whichResult = try await ssh.run(command)
        } catch {
            return ConnectionReport(succeeded: false, message: WakeCopy.couldNotRunSSH)
        }

        let path = whichResult.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if whichResult.exitCode == 0, !path.isEmpty {
            return ConnectionReport(succeeded: true, message: "Connected. The bridge can send wake packets.")
        }
        return ConnectionReport(
            succeeded: false,
            message: "Connected, but the bridge is missing the wakeonlan command. Install it there, then connect again."
        )
    }

    private func reportSetupFailure(
        device: Device,
        settings: BridgeSettings,
        onUpdate: @escaping @Sendable (DevicePhase) async -> Void
    ) async -> Bool {
        if let message = Validation.settingsMessage(settings) ?? Validation.deviceMessage(device) {
            _ = await publish(.failed(message), onUpdate)
            return true
        }
        return false
    }

    private func probe(device: Device, settings: BridgeSettings) async -> ProbeResult {
        do {
            let command = try CommandBuilder.reachability(
                ip: device.ipAddress,
                settings: settings,
                check: device.onlineCheck
            )
            let result = try await ssh.run(command)
            switch result.exitCode {
            case 0:
                return .online
            case 1:
                // The check exits 1 when the computer does not answer.
                return .offline
            default:
                return .failed(explained(SSHFailureFormatting.message(for: result), result, settings))
            }
        } catch let error as InputError {
            return .failed(error.description)
        } catch {
            return .failed(WakeCopy.couldNotRunSSH)
        }
    }

    private func sendMagicPacket(device: Device, settings: BridgeSettings) async -> PacketResult {
        do {
            let command = try CommandBuilder.wakeBurst(
                mac: device.macAddress,
                broadcast: device.broadcastAddress,
                settings: settings
            )
            let result = try await ssh.run(command)
            if result.exitCode == 0 {
                return .sent
            }
            return .failed(explained(SSHFailureFormatting.message(for: result, missingCommand: "wakeonlan"), result, settings))
        } catch let error as InputError {
            return .failed(error.description)
        } catch {
            return .failed(WakeCopy.couldNotRunSSH)
        }
    }

    private func interfaceListing(settings: BridgeSettings) async -> [InterfaceAddress] {
        do {
            let command = try CommandBuilder.interfaceAddresses(settings: settings)
            let result = try await ssh.run(command)
            guard result.exitCode == 0 else { return [] }
            return LAN.parseAddresses(result.stdout)
        } catch {
            return []
        }
    }

    private func explained(_ message: String, _ result: SSHResult, _ settings: BridgeSettings) -> String {
        SSHFailureFormatting.withDetail(message, result: result, enabled: settings.showConnectionDetail)
    }

    private func publish(
        _ phase: DevicePhase,
        _ onUpdate: @escaping @Sendable (DevicePhase) async -> Void
    ) async -> Bool {
        if Task.isCancelled { return false }
        await onUpdate(phase)
        return !Task.isCancelled
    }

    private func timeString() -> String {
        WakeCopy.timeString(clock())
    }

    static let pollInterval: TimeInterval = 3
}
