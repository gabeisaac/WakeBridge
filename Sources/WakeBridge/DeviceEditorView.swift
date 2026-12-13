import SwiftUI
import WakeBridgeCore

enum OnlineKind: String, CaseIterable, Equatable {
    case any
    case ping
    case port

    var title: String {
        switch self {
        case .any: return "Any reply"
        case .ping: return "Ping only"
        case .port: return "One TCP port"
        }
    }
}

struct DeviceDraft: Equatable {
    var name: String
    var macAddress: String
    var ipAddress: String
    var broadcastAddress: String
    var timeoutSeconds: Int
    var includeInWakeAll: Bool
    var lockBroadcast: Bool
    var onlineKind: OnlineKind
    var onlinePort: Int
    var openWhenOnline: String
    var icon: String
    var bridgeID: UUID?

    init() {
        name = ""
        macAddress = ""
        ipAddress = ""
        broadcastAddress = Device.defaultBroadcast
        timeoutSeconds = Device.defaultTimeoutSeconds
        includeInWakeAll = true
        lockBroadcast = false
        onlineKind = .any
        onlinePort = 3389
        openWhenOnline = ""
        icon = DeviceIcon.pc.rawValue
        bridgeID = nil
    }

    init(device: Device) {
        name = device.name
        macAddress = device.macAddress
        ipAddress = device.ipAddress
        broadcastAddress = device.broadcastAddress
        timeoutSeconds = device.timeoutSeconds
        includeInWakeAll = device.includeInWakeAll
        lockBroadcast = device.lockBroadcast
        openWhenOnline = device.openWhenOnline
        icon = device.icon
        bridgeID = device.bridgeID
        switch device.onlineCheck {
        case .any:
            onlineKind = .any
            onlinePort = 3389
        case .ping:
            onlineKind = .ping
            onlinePort = 3389
        case .port(let port):
            onlineKind = .port
            onlinePort = port
        }
    }

    var nameError: String? { Validation.nameMessage(name) }
    var macError: String? { Validation.macMessage(macAddress) }
    var ipError: String? { Validation.ipv4Message(ipAddress) }
    var broadcastError: String? { Validation.broadcastMessage(broadcastAddress) }
    var timeoutError: String? { Validation.timeoutMessage(timeoutSeconds) }
    var portError: String? { onlineKind == .port ? Validation.portMessage(onlinePort) : nil }
    var openError: String? { OpenLink.message(openWhenOnline) }

    var isValid: Bool {
        nameError == nil && macError == nil && ipError == nil && broadcastError == nil
            && timeoutError == nil && portError == nil && openError == nil
    }

    var onlineCheck: OnlineCheck {
        switch onlineKind {
        case .any: return .any
        case .ping: return .ping
        case .port: return .port(onlinePort)
        }
    }

    func makeDevice(id: UUID) -> Device? {
        guard isValid, let mac = Validation.normalizedMAC(macAddress) else { return nil }
        return Device(
            id: id,
            name: Validation.trimmed(name),
            macAddress: mac,
            ipAddress: Validation.trimmed(ipAddress),
            broadcastAddress: Validation.trimmed(broadcastAddress),
            timeoutSeconds: timeoutSeconds,
            includeInWakeAll: includeInWakeAll,
            lockBroadcast: lockBroadcast,
            onlineCheck: onlineCheck,
            openWhenOnline: Validation.trimmed(openWhenOnline),
            icon: DeviceIcon.symbol(for: icon),
            bridgeID: bridgeID
        )
    }
}

struct DeviceEditorView: View {
    @EnvironmentObject private var model: AppModel
    @State private var draft: DeviceDraft
    @State private var showErrors = false
    @State private var showIconPicker = false
    @State private var showScan = false

    private let deviceID: UUID
    private let title: String
    private let onSave: (Device) -> Void
    private let onCancel: () -> Void

    init(device: Device?, title: String, onSave: @escaping (Device) -> Void, onCancel: @escaping () -> Void) {
        let draft = device.map(DeviceDraft.init) ?? DeviceDraft()
        _draft = State(initialValue: draft)
        deviceID = device?.id ?? UUID()
        self.title = title
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        Group {
            if showIconPicker {
                iconChooser
            } else {
                ScrollView {
                    form
                }
            }
        }
        .frame(width: 480, height: 560)
        .onAppear {
            if draft.bridgeID == nil {
                draft.bridgeID = model.bridges.first?.id
            }
        }
        .sheet(isPresented: $showScan) {
            NetworkScanSheet(bridgeID: draft.bridgeID ?? model.bridges.first?.id) { found in
                draft.ipAddress = found.ipAddress
                draft.macAddress = found.macAddress
                if draft.broadcastAddress == Device.defaultBroadcast || draft.broadcastAddress.isEmpty {
                    draft.broadcastAddress = found.broadcastAddress
                }
                if Validation.trimmed(draft.name).isEmpty {
                    draft.name = found.ipAddress
                }
                showScan = false
            }
        }
    }

    /// Shown in place of the form. A popover from this sheet does not appear.
    private var iconChooser: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button("Back") { showIconPicker = false }
                Spacer(minLength: 8)
                DeviceIconTile(icon: draft.icon, size: 16)
                    .frame(width: 28, height: 28)
                Text(DeviceIcon.title(for: draft.icon))
                    .font(.headline)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            DeviceIconPicker(selected: draft.icon) { picked in
                draft.icon = picked.rawValue
                showIconPicker = false
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.title2.weight(.semibold))

            iconRow
            if BridgeList.showsChooser(model.bridges) {
                Picker("Bridge", selection: bridgeSelection) {
                    ForEach(model.bridges) { bridge in
                        Text(bridge.title).tag(bridge.id)
                    }
                }
                Text("The bridge that can reach this computer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            field("Name", text: $draft.name, error: visible(draft.nameError), prompt: "Office PC")
            field(
                "MAC address",
                text: $draft.macAddress,
                error: visible(draft.macError),
                prompt: "aa:bb:cc:dd:ee:ff",
                monospaced: true,
                caption: "The Ethernet address. Use it when it differs from Wi-Fi."
            )
            field(
                "IP address",
                text: $draft.ipAddress,
                error: visible(draft.ipError),
                prompt: "192.168.1.10",
                monospaced: true,
                caption: "The address the bridge checks on your network."
            )
            Button("Scan network") { showScan = true }
                .help("Asks the bridge which computers are on its local network. Choose which ones to add.")
            Text("The bridge pings its own network and lists the addresses that answer. A sleeping computer may not appear.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker(selection: $draft.onlineKind) {
                ForEach(OnlineKind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            } label: {
                HelpLabel("Online when", help: "Any reply accepts ping, Remote Desktop, or SSH. Ping only ignores those ports.")
            }
            if draft.onlineKind == .port {
                Stepper(value: $draft.onlinePort, in: 1...65535) {
                    Text("Port \(draft.onlinePort)")
                }
                if let error = visible(draft.portError) {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            field(
                "Broadcast address",
                text: $draft.broadcastAddress,
                error: visible(draft.broadcastError),
                prompt: Device.defaultBroadcast,
                monospaced: true,
                caption: "Where the wake packet goes. The first wake fills in 192.168.0.255 from the bridge. An address you change is kept."
            )
            Toggle(isOn: $draft.lockBroadcast) {
                HelpLabel("Lock broadcast address", help: "A wake will not replace this address, including when it is still 192.168.0.255.")
            }
            Toggle(isOn: $draft.includeInWakeAll) {
                HelpLabel("Include in Wake All", help: "Wake All skips this computer when this is off. Its Wake button still works.")
            }

            VStack(alignment: .leading, spacing: 4) {
                Stepper(value: $draft.timeoutSeconds, in: Validation.minimumTimeout...Validation.maximumTimeout) {
                    Text("Timeout: \(draft.timeoutSeconds) seconds")
                }
                Text("How long to wait for the computer to come online.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = visible(draft.timeoutError) {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            field(
                "Open when online",
                text: $draft.openWhenOnline,
                error: visible(draft.openError),
                prompt: "vnc://192.168.1.10",
                caption: "Optional. After a wake finds it newly online, this Mac opens the address. A status check does not."
            )

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    showErrors = true
                    guard let device = draft.makeDevice(id: deviceID) else { return }
                    onSave(device)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }

    private var bridgeSelection: Binding<UUID> {
        Binding(
            get: { draft.bridgeID ?? model.bridges.first?.id ?? UUID() },
            set: { draft.bridgeID = $0 }
        )
    }

    private var iconRow: some View {
        HStack(spacing: 10) {
            DeviceIconTile(icon: draft.icon, size: 16)
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("Icon")
                    .font(.headline)
                Text(DeviceIcon.title(for: draft.icon))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Choose") { showIconPicker = true }
                .help("Choose the icon shown beside this computer.")
        }
    }

    private func visible(_ error: String?) -> String? {
        showErrors ? error : nil
    }

    @ViewBuilder
    private func field(
        _ title: String,
        text: Binding<String>,
        error: String?,
        prompt: String,
        monospaced: Bool = false,
        caption: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            TextField(prompt, text: text)
                .textFieldStyle(.roundedBorder)
                .font(monospaced ? .body.monospaced() : .body)
            if let caption, error == nil {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct NetworkScanSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var bridgeID: UUID?
    var onUse: (DiscoveredDevice) -> Void

    @State private var result: NetworkScanResult?
    @State private var selected: Set<String> = []
    @State private var running = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Scan network")
                .font(.title2.weight(.semibold))
            if running {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Asking the bridge which computers are on its network…")
                        .foregroundStyle(.secondary)
                }
            } else if let result {
                if let message = result.message {
                    Text(message)
                        .foregroundStyle(result.devices.isEmpty ? Color.red : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !result.summary.isEmpty {
                    Text(result.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                List(result.devices) { device in
                    let saved = alreadySaved(device)
                    Toggle(isOn: binding(for: device, saved: saved)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.ipAddress)
                            Text(saved ? "\(device.macAddress) · Already added" : device.macAddress)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(saved)
                }
            }
            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Use for this computer") { useSelected() }
                    .disabled(selected.count != 1)
                Button("Add selected") { addSelected() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selected.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460, height: 480)
        .task { await scan() }
    }

    private func binding(for device: DiscoveredDevice, saved: Bool) -> Binding<Bool> {
        Binding(
            get: { saved || selected.contains(device.macAddress) },
            set: { isOn in
                if saved { return }
                if isOn {
                    selected.insert(device.macAddress)
                } else {
                    selected.remove(device.macAddress)
                }
            }
        )
    }

    private func alreadySaved(_ device: DiscoveredDevice) -> Bool {
        model.devices.contains { Validation.normalizedMAC($0.macAddress) == device.macAddress }
    }

    private func chosen() -> [DiscoveredDevice] {
        result?.devices.filter { selected.contains($0.macAddress) } ?? []
    }

    private func useSelected() {
        guard let device = chosen().first else { return }
        onUse(device)
    }

    private func addSelected() {
        model.addDiscovered(chosen(), bridgeID: bridgeID)
        dismiss()
    }

    private func scan() async {
        let found = await model.scanNetwork(bridgeID: bridgeID)
        if Task.isCancelled { return }
        result = found
        running = false
    }
}
