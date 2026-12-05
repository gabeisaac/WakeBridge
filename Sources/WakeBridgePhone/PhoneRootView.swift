import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum PhoneOnlineKind: String, CaseIterable, Equatable {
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
    var onlineKind: PhoneOnlineKind
    var onlinePort: Int
    var openWhenOnline: String
    var icon: String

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
            icon: DeviceIcon.symbol(for: icon)
        )
    }
}

struct PhoneRootView: View {
    @EnvironmentObject private var model: PhoneModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var editor: Editor?
    @State private var password = ""
    @State private var showAdvanced = false
    @State private var editingBridge = false
    @State private var exportFile: ShareFile?
    @State private var showImporter = false
    @State private var pendingImport: Data?
    @State private var showImportChoice = false
    @State private var pendingDelete: Device?
    @State private var showForgetLogin = false
    @State private var iconTarget: Device?

    /// The bar under the title. Dark keeps the near-black used on the Mac. Light uses a gray so it stays separate from the white page.
    private var brandBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "bolt.horizontal.circle")
                .font(.system(size: 16, weight: .medium))
            Text("WakeBridge")
                .font(.system(size: 16, weight: .semibold))
                .italic()
            Spacer(minLength: 8)
            if model.section == 0 {
                if !model.devices.isEmpty {
                    Button("Refresh") { model.refreshQuietly() }
                    Button("Wake All") { model.wakeAll() }
                }
                Button("Add") { editor = Editor(device: nil) }
            }
        }
        .font(.body.weight(.semibold))
        .lineLimit(1)
        .foregroundStyle(.white)
        .tint(.white)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .accessibilityElement(children: .contain)
        .background {
            ZStack {
                ShrimpGradient.fill
                TopGradientFill()
            }
            .ignoresSafeArea(edges: .top)
        }
        .background(PhoneStatusBarStyle())
    }

    private var sectionBarColor: Color {
        if model.interfaceScheme == .dark {
            return Color(red: 30.0 / 255, green: 30.0 / 255, blue: 30.0 / 255)
        }
        return Color(red: 228.0 / 255, green: 228.0 / 255, blue: 231.0 / 255)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $model.section) {
                    Text("Devices").tag(0)
                    Text("Settings").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background(sectionBarColor)

                if model.section == 0 {
                    deviceList
                } else {
                    settings
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                brandBar
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    model.refreshSystemAppearance()
                }
            }
            .sheet(item: $editor) { editor in
                NavigationStack {
                    PhoneDeviceForm(device: editor.device, onDelete: {
                        if let device = editor.device {
                            model.removeDevice(device.id)
                        }
                        self.editor = nil
                    }) { device in
                        if editor.device == nil {
                            model.addDevice(device)
                        } else {
                            model.updateDevice(device)
                        }
                        self.editor = nil
                    }
                }
            }
        }
        .onAppear { model.refreshQuietly() }
        .confirmationDialog(
            WakeSelection.wakeAllConfirmationTitle(for: model.wakeAllTargets),
            isPresented: Binding(get: { model.pendingWakeAll }, set: { model.pendingWakeAll = $0 }),
            titleVisibility: .visible
        ) {
            Button("Wake") { model.performWakeAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(WakeSelection.wakeAllConfirmationDetail(for: model.wakeAllTargets))
        }
        .confirmationDialog(
            "Remove \(pendingDelete?.name ?? "this computer")?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let pendingDelete {
                    model.removeDevice(pendingDelete.id)
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("Removes it from WakeBridge. The computer is left as it is.")
        }
        .confirmationDialog("Remove the login key from the bridge?", isPresented: $showForgetLogin, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { model.forgetBridgeLogin() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("WakeBridge signs in with it one last time to delete it. A key you chose yourself stays on this iPhone.")
        }
        .confirmationDialog("Import computers?", isPresented: $showImportChoice, titleVisibility: .visible) {
            Button("Replace the list") { applyImport(.replace) }
            Button("Add to the list") { applyImport(.add) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The login key stays on this iPhone.")
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let allowed = url.startAccessingSecurityScopedResource()
                defer { if allowed { url.stopAccessingSecurityScopedResource() } }
                pendingImport = try? Data(contentsOf: url)
                if pendingImport == nil {
                    model.transferMessage = "Couldn't read that file."
                } else {
                    showImportChoice = true
                }
            case .failure:
                model.transferMessage = "Couldn't read that file."
            }
        }
        .sheet(item: $iconTarget) { device in
            NavigationStack {
                DeviceIconPicker(selected: device.icon) { picked in
                    var copy = device
                    copy.icon = picked.rawValue
                    model.updateDevice(copy)
                    iconTarget = nil
                }
                .navigationTitle("Icon")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { iconTarget = nil }
                    }
                }
            }
        }
        .sheet(item: $exportFile) { file in
            ShareLink(item: file.url) {
                Text("Share WakeBridge.json")
                    .padding()
            }
            .presentationDetents([.medium])
        }
    }

    private var deviceList: some View {
        List {
            if model.devices.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No computers yet")
                        .font(.headline)
                    Text("The bridge stays on and wakes the other computers. Set it in Settings, then add a computer here. The list stays on this iPhone.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }
            ForEach(model.devices) { device in
                deviceRow(device)
                    .swipeActions {
                        Button("Edit") { editor = Editor(device: device) }
                            .tint(.indigo)
                        Button("Delete", role: .destructive) { pendingDelete = device }
                    }
            }
        }
        .overlay(alignment: .bottom) {
            if let saveError = model.saveError {
                Text(saveError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(8)
            }
        }
    }

    private func deviceRow(_ device: Device) -> some View {
        let phase = model.phase(for: device.id)
        return HStack(spacing: 12) {
            Button {
                iconTarget = device
            } label: {
                DeviceIconTile(icon: device.icon, size: 16)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change icon")
            PhoneStatus(phase: phase)
            Button {
                model.setFavorite(device.id)
            } label: {
                Image(systemName: model.favoriteDevice?.id == device.id ? "star.fill" : "star")
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(model.favoriteDevice?.id == device.id ? AnyShapeStyle(ShrimpGradient.fill) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.favoriteDevice?.id == device.id ? "Favorite" : "Set as favorite")
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .font(.body.weight(.semibold))
                Text("\(device.ipAddress) · \(device.macAddress)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !device.includeInWakeAll {
                    Text("Excluded from Wake All")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(phase.detail)
                    .font(.caption)
                    .foregroundStyle(phase.isFailed ? .red : .secondary)
            }
            Spacer(minLength: 8)
            if model.openOffer?.id == device.id {
                Button("Open") { model.openOffered() }
                    .buttonStyle(.bordered)
            }
            Button(phase.isWorking ? "Stop" : "Wake") {
                if phase.isWorking {
                    model.stop(device.id)
                } else {
                    model.wake(device)
                }
            }
                .buttonStyle(.borderedProminent)
                .tint(phase.isWorking ? .gray : .orange)
        }
        .padding(.vertical, 4)
    }

    private var settings: some View {
        Form {
            Section {
                Picker("Appearance", selection: appearanceBinding) {
                    Text("System").tag(AppAppearance.system)
                    Text("Light").tag(AppAppearance.light)
                    Text("Dark").tag(AppAppearance.dark)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("System matches the iPhone's appearance.")
            }
            Section {
                if showsBridgeForm {
                    TextField("Host", text: host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        TextField("SSH user", text: user)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        PhoneHelp(text: "The account on the bridge. It needs permission to send wake packets.")
                    }
                    SecureField("SSH password", text: $password)
                    Button(connectionTitle) { model.connect(password: password) }
                        .disabled(connectionIsRunning)
                    Text("The bridge stays on and wakes the other computers. A password is used once to create a login key and is not saved. If wakeonlan is missing, Connect installs it. Connect over Tailscale, or from the same network.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                        Button("Trust host key") { model.trust(replaceExisting: false) }
                        Button("Replace saved host key") { model.trust(replaceExisting: true) }
                        Text("Trust saves this bridge's identity. Replace forgets the saved one first. Use Replace only if you changed the bridge on purpose.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 8, height: 8)
                        Text("Connected to \(model.bridgeAddress)")
                            .foregroundStyle(Color.green)
                            .lineLimit(1)
                        Spacer(minLength: 12)
                        Button("Reconnect") { editingBridge = true }
                    }
                }
            } header: {
                Text("Bridge")
            } footer: {
                if !Validation.trimmed(model.settings.sshKeyPath).isEmpty {
                    HStack {
                        Spacer(minLength: 0)
                        Button("Forget bridge login") { showForgetLogin = true }
                            .font(.body)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .disabled(connectionIsRunning)
                        Spacer(minLength: 0)
                    }
                }
            }
            Section {
                Toggle("Ask before Wake All", isOn: preference(\.confirmWakeAll) { $0.confirmWakeAll = $1 })
                Toggle("Notify when a computer comes online", isOn: preference(\.notifyWhenOnline) { $0.notifyWhenOnline = $1 })
                Toggle("Notify when a wake fails", isOn: preference(\.notifyWhenFailed) { $0.notifyWhenFailed = $1 })
                Toggle("Notify if already on", isOn: preference(\.notifyWhenAlreadyOnline) { $0.notifyWhenAlreadyOnline = $1 })
            } header: {
                Text("Wake")
            } footer: {
                Text("Asks before Wake All, including a single computer. A computer that is already on stays quiet unless that notification is on.")
            }
            Section {
                Stepper(value: sshPortBinding, in: 1...65535) {
                    Text("SSH port: \(model.settings.sshPort)")
                }
                Stepper(value: timeoutBinding, in: 3...60) {
                    HStack(spacing: 4) {
                        Text("Connect timeout: \(model.settings.connectTimeoutSeconds) seconds")
                        PhoneHelp(text: "How long to wait for the bridge to answer.")
                    }
                }
                Stepper(value: packetBinding, in: 1...8) {
                    Text("Wake packets: \(model.settings.wakePacketCount)")
                }
                Toggle(isOn: preference(\.showConnectionDetail) { $0.showConnectionDetail = $1 }) {
                    HStack(spacing: 4) {
                        Text("Show connection detail")
                        PhoneHelp(text: "Shows the raw SSH message when a connection fails.")
                    }
                }
            } header: {
                Text("Connection")
            } footer: {
                Text("Use port 22 unless the bridge listens elsewhere. Packets are sent one second apart.")
            }
            Section {
                Button("Export computer list") {
                    if let url = try? model.exportFile() {
                        exportFile = ShareFile(url: url)
                    } else {
                        model.transferMessage = "Couldn't export the computer list."
                    }
                }
                Button("Import computer list") { showImporter = true }
                if let transferMessage = model.transferMessage {
                    Text(transferMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Transfer")
            } footer: {
                Text("The login key stays on this iPhone. A file that contains a private key is refused.")
            }
            if let text = connectionText {
                Section {
                    Text(text)
                        .foregroundStyle(connectionIsFailure ? .red : .primary)
                }
            }
        }
        .onChange(of: model.connection) { _, state in
            if case .failure = state {
                showAdvanced = true
                editingBridge = true
            }
            if case .success = state {
                editingBridge = false
            }
        }
    }

    private var showsBridgeForm: Bool {
        editingBridge || !model.bridgeIsConnected
    }

    private var host: Binding<String> {
        Binding(
            get: { model.settings.host },
            set: { value in model.updateSettings { $0.host = value } }
        )
    }

    private var user: Binding<String> {
        Binding(
            get: { model.settings.sshUser },
            set: { value in model.updateSettings { $0.sshUser = value } }
        )
    }

    private var connectionTitle: String {
        if case .running = model.connection { return "Connecting…" }
        return "Connect"
    }

    private var connectionIsRunning: Bool {
        if case .running = model.connection { return true }
        return false
    }

    private var connectionIsFailure: Bool {
        if case .failure = model.connection { return true }
        return false
    }

    private var appearanceBinding: Binding<AppAppearance> {
        Binding(
            get: { model.settings.appearance },
            set: { value in model.updatePreferences { $0.appearance = value } }
        )
    }

    private var sshPortBinding: Binding<Int> {
        Binding(get: { model.settings.sshPort }, set: { value in model.updatePreferences { $0.sshPort = value } })
    }

    private var timeoutBinding: Binding<Int> {
        Binding(get: { model.settings.connectTimeoutSeconds }, set: { value in model.updatePreferences { $0.connectTimeoutSeconds = value } })
    }

    private var packetBinding: Binding<Int> {
        Binding(get: { model.settings.wakePacketCount }, set: { value in model.updatePreferences { $0.wakePacketCount = value } })
    }

    private func preference(_ read: @escaping (BridgeSettings) -> Bool, _ write: @escaping (inout BridgeSettings, Bool) -> Void) -> Binding<Bool> {
        Binding(get: { read(model.settings) }, set: { value in model.updatePreferences { write(&$0, value) } })
    }

    private func applyImport(_ mode: ImportMode) {
        guard let pendingImport else { return }
        model.importPortable(pendingImport, mode: mode)
        self.pendingImport = nil
    }

    private var connectionText: String? {
        switch model.connection {
        case .idle, .running:
            return nil
        case .success(let text), .failure(let text):
            return text
        }
    }
}

private struct PhoneHelp: View {
    var text: String
    @State private var shown = false

    var body: some View {
        Button {
            shown = true
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Help")
        .popover(isPresented: $shown, arrowEdge: .top) {
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .padding(12)
                .frame(maxWidth: 280)
                .presentationCompactAdaptation(.popover)
        }
    }
}

private struct ShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct Editor: Identifiable {
    let id = UUID()
    let device: Device?
}

private struct PhoneDeviceForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var macAddress: String
    @State private var ipAddress: String
    @State private var broadcastAddress: String
    @State private var timeoutSeconds: Int
    @State private var includeInWakeAll: Bool
    @State private var lockBroadcast: Bool
    @State private var onlineKind: PhoneOnlineKind
    @State private var onlinePort: Int
    @State private var openWhenOnline: String
    @State private var icon: String
    @State private var showErrors = false
    @State private var showDeleteConfirm = false

    private let deviceID: UUID
    private let isNew: Bool
    private let onSave: (Device) -> Void
    private let onDelete: () -> Void

    init(device: Device?, onDelete: @escaping () -> Void = {}, onSave: @escaping (Device) -> Void) {
        let draft = device.map(DeviceDraft.init) ?? DeviceDraft()
        _name = State(initialValue: draft.name)
        _macAddress = State(initialValue: draft.macAddress)
        _ipAddress = State(initialValue: draft.ipAddress)
        _broadcastAddress = State(initialValue: draft.broadcastAddress)
        _timeoutSeconds = State(initialValue: draft.timeoutSeconds)
        _includeInWakeAll = State(initialValue: draft.includeInWakeAll)
        _lockBroadcast = State(initialValue: draft.lockBroadcast)
        _onlineKind = State(initialValue: draft.onlineKind)
        _onlinePort = State(initialValue: draft.onlinePort)
        _openWhenOnline = State(initialValue: draft.openWhenOnline)
        _icon = State(initialValue: draft.icon)
        deviceID = device?.id ?? UUID()
        isNew = device == nil
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        Form {
            if showErrors, let message = validationMessage {
                Section {
                    Text(message)
                        .foregroundStyle(.red)
                }
            }
            Section {
                NavigationLink {
                    DeviceIconChooser(icon: $icon)
                } label: {
                    HStack(spacing: 12) {
                        DeviceIconTile(icon: icon, size: 16)
                            .frame(width: 30, height: 30)
                        Text(DeviceIcon.title(for: icon))
                    }
                }
                .accessibilityLabel("Icon, \(DeviceIcon.title(for: icon))")
            }
            Section {
                TextField("Name", text: $name)
                TextField("MAC address", text: $macAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                Text("The Ethernet address. Use it when it differs from Wi-Fi.")
            }
            Section {
                TextField("IP address", text: $ipAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.numbersAndPunctuation)
                Picker("Online when", selection: $onlineKind) {
                    ForEach(PhoneOnlineKind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                if onlineKind == .port {
                    Stepper(value: $onlinePort, in: 1...65535) {
                        Text("Port \(onlinePort)")
                    }
                }
            } footer: {
                Text("The address the bridge checks. Any reply accepts ping, Remote Desktop, or SSH.")
            }
            Section {
                TextField("Broadcast address", text: $broadcastAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.numbersAndPunctuation)
                Toggle("Lock broadcast address", isOn: $lockBroadcast)
                Toggle("Include in Wake All", isOn: $includeInWakeAll)
            } footer: {
                Text("The first wake fills in 192.168.0.255 from the bridge. An address you change is kept. Lock keeps an address even when it is still the default. Wake All skips this computer when Include in Wake All is off.")
            }
            Section {
                Stepper(value: $timeoutSeconds, in: Validation.minimumTimeout...Validation.maximumTimeout) {
                    Text("Timeout: \(timeoutSeconds) seconds")
                }
            } footer: {
                Text("How long to wait for the computer to come online.")
            }
            Section {
                TextField("Open when online", text: $openWhenOnline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                Text("Optional. After a wake finds it newly online, an Open button appears. A status check does not.")
            }
            if !isNew {
                Section {
                    Button("Delete", role: .destructive) { showDeleteConfirm = true }
                }
            }
        }
        .confirmationDialog("Remove \(name.isEmpty ? "this computer" : name)?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { onDelete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes it from WakeBridge. The computer is left as it is.")
        }
        .navigationTitle(isNew ? "Add Device" : "Edit Device")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
            }
        }
    }

    private var draft: DeviceDraft {
        var draft = DeviceDraft()
        draft.name = name
        draft.macAddress = macAddress
        draft.ipAddress = ipAddress
        draft.broadcastAddress = broadcastAddress
        draft.timeoutSeconds = timeoutSeconds
        draft.includeInWakeAll = includeInWakeAll
        draft.lockBroadcast = lockBroadcast
        draft.onlineKind = onlineKind
        draft.onlinePort = onlinePort
        draft.openWhenOnline = openWhenOnline
        draft.icon = icon
        return draft
    }

    private var validationMessage: String? {
        draft.nameError ?? draft.macError ?? draft.ipError ?? draft.broadcastError ?? draft.timeoutError ?? draft.portError ?? draft.openError
    }

    private func save() {
        showErrors = true
        guard let device = draft.makeDevice(id: deviceID) else { return }
        onSave(device)
    }
}

private struct DeviceIconChooser: View {
    @Binding var icon: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DeviceIconPicker(selected: icon) { picked in
            icon = picked.rawValue
            dismiss()
        }
        .navigationTitle("Icon")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PhoneStatus: View {
    var phase: DevicePhase

    var body: some View {
        ZStack {
            if phase.isWorking {
                ProgressView()
                    .controlSize(.small)
                    .tint(.orange)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 10, height: 10)
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityLabel(phase.accessibilityLabel)
    }

    private var color: Color {
        switch phase {
        case .unknown:
            return Color(uiColor: .systemGray)
        case .working:
            return .orange
        case .online:
            return Color(uiColor: .systemGreen)
        case .failed:
            return Color(uiColor: .systemRed)
        case .stopped:
            return Color(uiColor: .systemGray)
        }
    }
}

enum ShrimpGradient {
    static let purple = Color(red: 0x85 / 255, green: 0x59 / 255, blue: 0xA5 / 255)
    static let teal = Color(red: 0x59 / 255, green: 0xA5 / 255, blue: 0x9A / 255)
    static let fill = LinearGradient(
        stops: [
            .init(color: purple, location: 0.10),
            .init(color: teal, location: 0.90)
        ],
        startPoint: .leading,
        endPoint: .trailing
    )
}

/// Draws the header gradient up into the status bar. The bar itself is clipped.
private struct TopGradientFill: UIViewRepresentable {
    func makeUIView(context: Context) -> Fill { Fill() }
    func updateUIView(_ uiView: Fill, context: Context) {}

    final class Fill: UIView {
        private let gradient = CAGradientLayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            gradient.colors = [
                UIColor(red: 0x85 / 255, green: 0x59 / 255, blue: 0xA5 / 255, alpha: 1).cgColor,
                UIColor(red: 0x59 / 255, green: 0xA5 / 255, blue: 0x9A / 255, alpha: 1).cgColor
            ]
            gradient.locations = [0.10, 0.90]
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            layer.addSublayer(gradient)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layoutSubviews() {
            super.layoutSubviews()
            var ancestor = superview
            var steps = 0
            while let view = ancestor, steps < 6 {
                view.clipsToBounds = false
                ancestor = view.superview
                steps += 1
            }
            let top = window?.safeAreaInsets.top ?? 0
            gradient.frame = CGRect(x: 0, y: -top, width: bounds.width, height: bounds.height + top)
        }
    }
}

private struct PhoneStatusBarStyle: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigationController?.navigationBar.barStyle = .black
        }
    }
}
