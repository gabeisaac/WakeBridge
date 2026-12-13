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
    @State private var showBridgeChooser = false
    @State private var iconTarget: Device?
    @State private var showAbout = false

    /// The bar under the title. Dark keeps the near-black used on the Mac. Light uses a gray so it stays separate from the white page.
    private var brandBar: some View {
        HStack(spacing: 7) {
            Button {
                showAbout = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "bolt.horizontal.circle")
                        .font(.system(size: 16, weight: .medium))
                    Text("WakeBridge")
                        .font(.system(size: 16, weight: .semibold))
                        .italic()
                }
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("WakeBridge")
            .accessibilityHint("About and how to use WakeBridge")
            Spacer(minLength: 8)
            if model.section == 0 {
                HStack(spacing: 6) {
                    if !model.devices.isEmpty {
                        BrandBarButton(title: "Refresh") { model.refreshQuietly() }
                        BrandBarButton(title: "Wake All") { model.wakeAll() }
                    }
                    BrandBarButton(title: "Add") { editor = Editor(device: nil) }
                }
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
                HStack(spacing: 10) {
                    Picker("Section", selection: $model.section) {
                        Text("Devices").tag(0)
                        Text("Settings").tag(1)
                    }
                    .pickerStyle(.segmented)
                    if BridgeList.showsChooser(model.bridges) {
                        Button("\(model.bridges.count) bridges") { showBridgeChooser = true }
                            .font(.callout)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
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
            .sheet(isPresented: $showBridgeChooser) {
                NavigationStack {
                    List(model.bridges) { bridge in
                        Button {
                            showBridgeChooser = false
                            model.section = 1
                            model.bridgeToEdit = bridge.id
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bridge.title)
                                Text("\(bridge.address) · \(model.bridgeStatus(bridge))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .navigationTitle("Bridges")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showBridgeChooser = false }
                        }
                    }
                }
            }
            .sheet(isPresented: bridgeEditorPresented) {
                if let id = model.bridgeToEdit, let bridge = model.bridges.first(where: { $0.id == id }) {
                    PhoneBridgeEditor(bridge: bridge)
                        .environmentObject(model)
                }
            }
        }
        .onAppear { model.refreshQuietly() }
        .sheet(isPresented: $showAbout) {
            AboutGuide()
        }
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
                if BridgeList.showsChooser(model.bridges), let title = model.bridge(for: device)?.title {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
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
            Button {
                if phase.isWorking {
                    model.stop(device.id)
                } else {
                    model.wake(device)
                }
            } label: {
                Text(phase.isWorking ? "Stop" : "Wake")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background {
                        Capsule()
                            .fill(phase.isWorking ? AnyShapeStyle(Color(uiColor: .systemGray)) : AnyShapeStyle(ShrimpGradient.fill))
                    }
            }
            .buttonStyle(.plain)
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
                if BridgeList.showsChooser(model.bridges) {
                    ForEach(model.bridges) { bridge in
                        Button {
                            model.bridgeToEdit = bridge.id
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(bridge.title)
                                    Text("\(bridge.address) · \(model.bridgeStatus(bridge))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                    Button("Add Bridge") {
                        model.bridgeToEdit = model.prepareNewBridge()
                    }
                } else if showsBridgeForm {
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
                    connectionNote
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
                    connectionNote
                }
            } header: {
                Text(BridgeList.showsChooser(model.bridges) ? "Bridges" : "Bridge")
            } footer: {
                if !BridgeList.showsChooser(model.bridges) {
                    Button("Add another bridge") {
                        model.bridgeToEdit = model.prepareNewBridge()
                    }
                    .disabled(connectionIsRunning)
                }
                if !BridgeList.showsChooser(model.bridges), !Validation.trimmed(model.settings.sshKeyPath).isEmpty {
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
                if !BridgeList.showsChooser(model.bridges) {
                    Stepper(value: sshPortBinding, in: 1...65535) {
                        Text("SSH port: \(model.settings.sshPort)")
                    }
                    Stepper(value: timeoutBinding, in: 3...60) {
                        HStack(spacing: 4) {
                            Text("Connect timeout: \(model.settings.connectTimeoutSeconds) seconds")
                            PhoneHelp(text: "How long to wait for the bridge to answer.")
                        }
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
                Text("Saves the computers and the bridges. The login keys stay on this iPhone. A file that contains a private key is refused.")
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

    private var bridgeEditorPresented: Binding<Bool> {
        Binding(
            get: { model.bridgeToEdit != nil },
            set: { if !$0 { model.bridgeToEdit = nil } }
        )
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

    @ViewBuilder
    private var connectionNote: some View {
        if let text = connectionText {
            Text(text)
                .font(.footnote)
                .foregroundStyle(connectionIsFailure ? Color.red : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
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
    @EnvironmentObject private var model: PhoneModel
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
    @State private var bridgeID: UUID?
    @State private var showErrors = false
    @State private var showDeleteConfirm = false
    @State private var showScan = false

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
        _bridgeID = State(initialValue: draft.bridgeID)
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
            if BridgeList.showsChooser(model.bridges) {
                Section {
                    Picker("Bridge", selection: bridgeSelection) {
                        ForEach(model.bridges) { bridge in
                            Text(bridge.title).tag(bridge.id)
                        }
                    }
                } footer: {
                    Text("The bridge that can reach this computer.")
                }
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
                Button("Scan network") { showScan = true }
            } footer: {
                Text("The address the bridge checks. Scan network asks the bridge which computers are on its local network. Any reply accepts ping, Remote Desktop, or SSH.")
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
        .sheet(isPresented: $showScan) {
            PhoneNetworkScan(bridgeID: bridgeID ?? model.bridges.first?.id) { found in
                ipAddress = found.ipAddress
                macAddress = found.macAddress
                if broadcastAddress == Device.defaultBroadcast || broadcastAddress.isEmpty {
                    broadcastAddress = found.broadcastAddress
                }
                if Validation.trimmed(name).isEmpty {
                    name = found.ipAddress
                }
                showScan = false
            }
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
        draft.bridgeID = bridgeID ?? model.bridges.first?.id
        return draft
    }

    private var bridgeSelection: Binding<UUID> {
        Binding(
            get: { bridgeID ?? model.bridges.first?.id ?? UUID() },
            set: { bridgeID = $0 }
        )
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

private struct PhoneNetworkScan: View {
    @EnvironmentObject private var model: PhoneModel
    @Environment(\.dismiss) private var dismiss
    var bridgeID: UUID?
    var onUse: (DiscoveredDevice) -> Void

    @State private var result: NetworkScanResult?
    @State private var selected: Set<String> = []
    @State private var running = true

    var body: some View {
        NavigationStack {
            Group {
                if running {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Asking the bridge which computers are on its network…")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                } else if let result {
                    List {
                        if let message = result.message {
                            Section {
                                Text(message)
                                    .foregroundStyle(result.devices.isEmpty ? .red : .secondary)
                            }
                        }
                        if !result.summary.isEmpty {
                            Section {
                                Text(result.summary)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Section {
                            ForEach(result.devices) { device in
                                let saved = model.devices.contains { Validation.normalizedMAC($0.macAddress) == device.macAddress }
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
                    }
                }
            }
            .navigationTitle("Scan network")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { addSelected() }
                        .disabled(selected.isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Use for this computer") { useSelected() }
                        .disabled(selected.count != 1)
                }
            }
            .task { await scan() }
        }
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

private struct BrandBarButton: View {
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                }
        }
        .buttonStyle(.plain)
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

private struct PhoneBridgeEditor: View {
    @EnvironmentObject private var model: PhoneModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Bridge
    @State private var password = ""
    @State private var showRemove = false
    private let startedEmpty: Bool

    init(bridge: Bridge) {
        _draft = State(initialValue: bridge)
        let host = Validation.trimmed(bridge.host)
        let user = Validation.trimmed(bridge.sshUser)
        startedEmpty = host.isEmpty && user.isEmpty && Validation.trimmed(bridge.name).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                } footer: {
                    Text("Optional. The computer list uses this when you have more than one bridge.")
                }
                Section {
                    TextField("Host", text: $draft.host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("SSH user", text: $draft.sshUser)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("SSH password", text: $password)
                    Button(model.connection == .running ? "Connecting…" : "Connect") { connect() }
                        .disabled(model.connection == .running || !canConnect)
                    if case .success(let message) = model.connection {
                        Text(message)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if case .failure(let message) = model.connection {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } footer: {
                    Text("A password is used once to create a login key and is not saved. If wakeonlan is missing, Connect installs it.")
                }
                Section {
                    Stepper(value: $draft.sshPort, in: 1...65535) {
                        Text("SSH port: \(draft.sshPort)")
                    }
                    Stepper(value: $draft.connectTimeoutSeconds, in: 3...60) {
                        Text("Connect timeout: \(draft.connectTimeoutSeconds) seconds")
                    }
                }
                if let saveError = model.saveError {
                    Section {
                        Text(saveError).foregroundStyle(.red)
                    }
                }
                if model.bridges.contains(where: { $0.id == draft.id }) {
                    Section {
                        Button("Remove", role: .destructive) { showRemove = true }
                    }
                }
            }
            .navigationTitle(Validation.trimmed(draft.name).isEmpty ? "Bridge" : draft.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { cancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canConnect)
                }
            }
            .confirmationDialog(
                BridgeList.removalTitle(name: draft.title, computers: model.computers(on: draft.id)),
                isPresented: $showRemove,
                titleVisibility: .visible
            ) {
                Button("Remove", role: .destructive) {
                    model.removeBridge(draft.id)
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(BridgeList.removalDetail)
            }
            .onChange(of: model.bridges) { _, bridges in
                if let fresh = bridges.first(where: { $0.id == draft.id }) {
                    draft.sshKeyPath = fresh.sshKeyPath
                }
            }
        }
    }

    private var canConnect: Bool {
        Validation.hostMessage(draft.host) == nil && Validation.userMessage(draft.sshUser) == nil
    }

    private func connect() {
        let entered = password
        password = ""
        model.updateBridge(draft)
        guard model.saveError == nil else { return }
        if entered.isEmpty {
            model.testBridge(draft)
        } else {
            model.connectBridge(draft, password: entered)
        }
    }

    private func save() {
        model.updateBridge(draft)
        if model.saveError == nil { dismiss() }
    }

    private func cancel() {
        if startedEmpty, model.computers(on: draft.id) == 0 {
            let savedHost = Validation.trimmed(model.bridges.first { $0.id == draft.id }?.host ?? "")
            if savedHost.isEmpty { model.removeBridge(draft.id) }
        }
        dismiss()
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
