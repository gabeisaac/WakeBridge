import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WakeBridgeCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var password = ""
    @State private var showAdvanced = false
    @State private var editingBridge = false
    @State private var pendingImport: Data?
    @State private var showImportChoice = false
    @State private var transferMessage: String?
    @ObservedObject private var updater = MacUpdater.shared

    var body: some View {
        Form {
            Section {
                if BridgeList.showsChooser(model.bridges) {
                    bridgeList
                } else if showsBridgeForm {
                    bridgeForm
                } else {
                    connectedRow
                }
                if !BridgeList.showsChooser(model.bridges) {
                    connectionResult
                }
            } header: {
                Text(BridgeList.showsChooser(model.bridges) ? "Bridges" : "Bridge")
            } footer: {
                if !BridgeList.showsChooser(model.bridges) {
                    Button("Add another bridge") {
                        model.bridgeToEdit = model.prepareNewBridge()
                    }
                    .disabled(busy)
                }
            }

            Section {
                Picker(selection: appearanceBinding) {
                    Text("System").tag(AppAppearance.system)
                    Text("Light").tag(AppAppearance.light)
                    Text("Dark").tag(AppAppearance.dark)
                } label: {
                    HelpLabel("Appearance", help: "System matches the appearance chosen in System Settings.")
                }
                .pickerStyle(.segmented)
                Toggle("Check devices when the menu opens", isOn: refreshBinding)
                Text("Checks whether each computer is on. This does not send a wake packet, but some computers turn on when they see this traffic.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(isOn: preference(\.showOfflineInMenuBar) { $0.showOfflineInMenuBar = $1 }) {
                    HelpLabel("Turn the menu bar icon red when a computer is offline", help: "Off leaves the icon quiet. On turns it red when a computer is offline or a wake fails. Each computer in the list still shows its own status.")
                }
                Toggle(isOn: loginBinding) {
                    HelpLabel("Launch at login", help: "Starts WakeBridge when you log in. The window stays closed.")
                }
                Picker(selection: rightClickBinding) {
                    Text("All included computers").tag(true)
                    Text("Favorite").tag(false)
                } label: {
                    HelpLabel("Right-click wakes", help: "Right-click the menu bar icon. Favorite is the starred computer, or the first one if none is starred.")
                }
                .pickerStyle(.radioGroup)
                Toggle(isOn: preference(\.confirmWakeAll) { $0.confirmWakeAll = $1 }) {
                    HelpLabel("Ask before Wake All", help: "Asks before Wake All, including a single computer and a right-click that wakes every included computer.")
                }
                HStack(alignment: .center, spacing: 8) {
                    HelpLabel("Wake Favorite shortcut", help: "Wakes the starred computer, or the first one if none is starred. Click the keys to change them.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HotKeyRecorder(
                        code: model.settings.hotKeyCode,
                        modifiers: model.settings.hotKeyModifiers,
                        enabled: model.settings.hotKeyEnabled
                    ) { code, modifiers in
                        model.updatePreferences {
                            $0.hotKeyEnabled = true
                            $0.hotKeyCode = code
                            $0.hotKeyModifiers = modifiers
                        }
                    }
                    .frame(width: 160, height: 22)
                    Button("Clear") {
                        model.updatePreferences { $0.hotKeyEnabled = false }
                    }
                }
                Toggle("Notify when a computer comes online", isOn: preference(\.notifyWhenOnline) { $0.notifyWhenOnline = $1 })
                Toggle("Notify when a wake fails", isOn: preference(\.notifyWhenFailed) { $0.notifyWhenFailed = $1 })
                Toggle(isOn: preference(\.notifyWhenAlreadyOnline) { $0.notifyWhenAlreadyOnline = $1 }) {
                    HelpLabel("Notify if already on", help: "A wake that finds the computer already on stays quiet unless this is on.")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Button("Check for Updates") { updater.check() }
                            .disabled(updater.isBusy)
                        HelpMark(text: "WakeBridge also checks when it opens, and once a day if it stays open. A newer release puts an Update button on the title bar. This button checks and installs now.")
                    }
                    if !updater.status.isEmpty {
                        Text(updater.status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let offer = updater.offer {
                        Text("WakeBridge \(offer.version) is available. Update on the title bar installs it and restarts.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let message = model.loginItemMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("App")
            }

            Section {
                if !BridgeList.showsChooser(model.bridges) {
                    Stepper(value: sshPortBinding, in: 1...65535) {
                        HelpLabel("SSH port: \(model.settings.sshPort)", help: "Use 22 unless the bridge listens on another port.")
                    }
                    Stepper(value: timeoutBinding, in: 3...60) {
                        HelpLabel("Connect timeout: \(model.settings.connectTimeoutSeconds) seconds", help: "How long to wait for the bridge to answer.")
                    }
                }
                Stepper(value: packetBinding, in: 1...8) {
                    HelpLabel("Wake packets: \(model.settings.wakePacketCount)", help: "How many packets to send, one second apart.")
                }
                Toggle(isOn: preference(\.showConnectionDetail) { $0.showConnectionDetail = $1 }) {
                    HelpLabel("Show connection detail", help: "Shows the raw SSH message when a connection fails.")
                }
            } header: {
                Text("Connection")
            }

            Section {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Button("Export computer list") { exportList() }
                    HelpMark(text: "Saves the computers and the bridges. The login keys stay on this Mac.")
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Button("Import computer list") { importList() }
                    HelpMark(text: "Adds to the list or replaces it. A file that contains a private key is refused.")
                }
                if let transferMessage {
                    Text(transferMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Transfer")
            }
        }
        .confirmationDialog("Import computers?", isPresented: $showImportChoice, titleVisibility: .visible) {
            Button("Replace the list") { applyImport(.replace) }
            Button("Add to the list") { applyImport(.add) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The login key stays on this Mac.")
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { model.refreshLoginItemStatus() }
        .onDisappear { password = "" }
        .onChange(of: model.connectionTest) { newValue in
            if case .failure = newValue {
                showAdvanced = true
                editingBridge = true
            }
            if case .success = newValue {
                editingBridge = false
            }
        }
    }

    private var bridgeList: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.bridges) { bridge in
                Button {
                    model.bridgeToEdit = bridge.id
                } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(bridge.hasSavedLogin ? Color(nsColor: .systemGreen) : Color(nsColor: .systemGray))
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bridge.title)
                                .foregroundStyle(.primary)
                            Text("\(bridge.address) · \(model.bridgeStatus(bridge))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            Button("Add Bridge") {
                model.bridgeToEdit = model.prepareNewBridge()
            }
        }
    }

    private var showsBridgeForm: Bool {
        editingBridge || !model.bridgeIsConnected
    }

    private var connectedRow: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color(nsColor: .systemGreen))
                .frame(width: 8, height: 8)
            Text("Connected to \(model.bridgeAddress)")
                .foregroundStyle(Color(nsColor: .systemGreen))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 12)
            Button("Reconnect") {
                editingBridge = true
            }
            .help("Sign in again, or switch to a different bridge.")
            if !Validation.trimmed(model.settings.sshKeyPath).isEmpty {
                Button("Forget bridge login") { confirmForgetLogin() }
                    .disabled(busy)
            }
        }
    }

    @ViewBuilder
    private var bridgeForm: some View {
        TextField(text: hostBinding) {
            HelpLabel("Host", help: "The computer you leave on. A Tailscale name or a local IP both work.")
        }
        if let error = Validation.hostMessage(model.settings.host) {
            errorText(error)
        }
        TextField(text: userBinding) {
            HelpLabel("SSH user", help: "The account on the bridge. It needs permission to send wake packets.")
        }
        if let error = Validation.userMessage(model.settings.sshUser) {
            errorText(error)
        }
        SecureField("SSH password", text: $password)
        HStack(spacing: 10) {
            Button("Connect") {
                let entered = password
                password = ""
                if entered.isEmpty {
                    model.testConnection()
                } else {
                    model.installKeyLogin(password: entered)
                }
            }
            .help("With a password, creates a login key and installs wakeonlan if it is missing. Without one, checks the key you already have.")
            .disabled(busy || !model.bridgeSettingsAreValid)
            if busy {
                ProgressView()
                    .controlSize(.small)
                Text("Connecting…")
                    .foregroundStyle(.secondary)
            }
        }
        Text("The bridge stays on and wakes the other computers. A password is used once to create a login key and is not saved. If wakeonlan is missing, Connect installs it.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if !Validation.trimmed(model.settings.sshKeyPath).isEmpty {
            Button("Forget bridge login") { confirmForgetLogin() }
                .disabled(busy)
        }
        DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
            LabeledContent("SSH key") {
                HStack(spacing: 8) {
                    TextField("Optional", text: keyBinding)
                        .help("Leave this empty and Connect creates a key. Or choose one you already have.")
                    Button("Choose…") { chooseKey() }
                    if !Validation.trimmed(model.settings.sshKeyPath).isEmpty {
                        Button("Clear") {
                            model.updateSettings { $0.sshKeyPath = "" }
                        }
                    }
                }
            }
            if let error = Validation.keyPathMessage(model.settings.sshKeyPath) {
                errorText(error)
            }
            HStack(spacing: 10) {
                Button("Test connection") {
                    model.testConnection()
                }
                .help("Checks the login and that the bridge can send wake packets. Does not wake a computer.")
                .disabled(busy || !model.bridgeSettingsAreValid)
                Button("Trust host key") {
                    model.trustBridge(replaceExisting: false)
                }
                .help("Saves the bridge's identity so later connections are allowed.")
                .disabled(busy || !model.bridgeSettingsAreValid)
                Button("Replace saved host key") {
                    model.trustBridge(replaceExisting: true)
                }
                .help("Forgets the saved identity, then saves the current one. Use this only after you replace or reinstall the bridge.")
                .disabled(busy || !model.bridgeSettingsAreValid)
            }
            Text("Use this when Connect reports an identity change, or to choose your own key.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var busy: Bool {
        model.connectionTest == .running
    }

    @ViewBuilder
    private var connectionResult: some View {
        switch model.connectionTest {
        case .idle, .running:
            EmptyView()
        case .success(let message):
            Label(message, systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color(nsColor: .systemGreen))
                .font(.callout)
        case .failure(let message):
            Label(message, systemImage: "xmark.circle.fill")
                .foregroundStyle(Color(nsColor: .systemRed))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hostBinding: Binding<String> {
        Binding(
            get: { model.settings.host },
            set: { newValue in model.updateSettings { $0.host = newValue } }
        )
    }

    private var userBinding: Binding<String> {
        Binding(
            get: { model.settings.sshUser },
            set: { newValue in model.updateSettings { $0.sshUser = newValue } }
        )
    }

    private var keyBinding: Binding<String> {
        Binding(
            get: { model.settings.sshKeyPath },
            set: { newValue in model.updateSettings { $0.sshKeyPath = newValue } }
        )
    }

    private var refreshBinding: Binding<Bool> {
        Binding(
            get: { model.settings.refreshOnMenuOpen },
            set: { model.setRefreshOnMenuOpen($0) }
        )
    }

    private var loginBinding: Binding<Bool> {
        Binding(
            get: { model.settings.launchAtLogin },
            set: { model.setLaunchAtLogin($0) }
        )
    }

    private var appearanceBinding: Binding<AppAppearance> {
        Binding(
            get: { model.settings.appearance },
            set: { value in model.updatePreferences { $0.appearance = value } }
        )
    }

    private var rightClickBinding: Binding<Bool> {
        Binding(
            get: { model.settings.rightClickWakesAll },
            set: { value in model.updatePreferences { $0.rightClickWakesAll = value } }
        )
    }

    private var sshPortBinding: Binding<Int> {
        Binding(
            get: { model.settings.sshPort },
            set: { value in model.updatePreferences { $0.sshPort = value } }
        )
    }

    private var timeoutBinding: Binding<Int> {
        Binding(
            get: { model.settings.connectTimeoutSeconds },
            set: { value in model.updatePreferences { $0.connectTimeoutSeconds = value } }
        )
    }

    private var packetBinding: Binding<Int> {
        Binding(
            get: { model.settings.wakePacketCount },
            set: { value in model.updatePreferences { $0.wakePacketCount = value } }
        )
    }

    private func preference(_ read: @escaping (BridgeSettings) -> Bool, _ write: @escaping (inout BridgeSettings, Bool) -> Void) -> Binding<Bool> {
        Binding(
            get: { read(model.settings) },
            set: { value in model.updatePreferences { write(&$0, value) } }
        )
    }

    private func confirmForgetLogin() {
        let alert = NSAlert()
        alert.messageText = "Remove the login key from the bridge?"
        alert.informativeText = "WakeBridge signs in with it one last time to delete it. A key you chose yourself stays on this Mac."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        alert.window.appearance = model.settings.appearance.nsAppearance
        NSApp.activateIgnoringOthers()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.forgetBridgeLogin()
    }

    private func exportList() {
        let panel = NSSavePanel()
        panel.title = "Export computer list"
        panel.nameFieldStringValue = "WakeBridge.json"
        panel.allowedContentTypes = [.json]
        NSApp.activateIgnoringOthers()
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try model.exportData().write(to: url)
                    transferMessage = "Saved the computer list without the login key."
                } catch {
                    transferMessage = "Couldn't export the computer list."
                }
            }
        }
    }

    private func importList() {
        let panel = NSOpenPanel()
        panel.title = "Import computer list"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        NSApp.activateIgnoringOthers()
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    pendingImport = try Data(contentsOf: url)
                    showImportChoice = true
                } catch {
                    transferMessage = "Couldn't read that file."
                }
            }
        }
    }

    private func applyImport(_ mode: ImportMode) {
        guard let pendingImport else { return }
        do {
            try model.importPortable(pendingImport, mode: mode)
            transferMessage = "Imported. Connect once if this Mac does not have the login key yet."
        } catch let error as PortableCopyError {
            transferMessage = error.description
        } catch {
            transferMessage = PortableCopyError.unreadable.description
        }
        self.pendingImport = nil
    }

    private func errorText(_ message: String) -> some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.red)
    }

    private func chooseKey() {
        let panel = NSOpenPanel()
        panel.title = "SSH private key"
        panel.message = "Choose the private key for this bridge."
        panel.prompt = "Choose"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        let sshDirectory = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent(".ssh", isDirectory: true)
        panel.directoryURL = sshDirectory
        NSApp.activateIgnoringOthers()
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                model.updateSettings { $0.sshKeyPath = url.path }
            }
        }
    }
}

struct HelpLabel: View {
    var title: String
    var help: String

    init(_ title: String, help: String) {
        self.title = title
        self.help = help
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title)
            HelpMark(text: help)
        }
    }
}

struct HelpMark: View {
    var text: String
    @State private var shown = false
    @State private var hoverToken = 0

    var body: some View {
        Button {
            shown = true
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .frame(width: 13, height: 13)
        .alignmentGuide(.firstTextBaseline) { dimensions in
            dimensions[.bottom] - 2
        }
        .onHover { inside in
            hoverToken += 1
            let token = hoverToken
            guard inside else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                if token == hoverToken {
                    shown = true
                }
            }
        }
        .popover(isPresented: $shown, arrowEdge: .top) {
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: 260, alignment: .leading)
                .padding(12)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityLabel("Help")
        .accessibilityHint(text)
    }
}

private struct HotKeyRecorder: NSViewRepresentable {
    var code: Int
    var modifiers: Int
    var enabled: Bool
    var onRecord: (Int, Int) -> Void

    func makeNSView(context: Context) -> HotKeyField {
        let view = HotKeyField()
        view.onRecord = onRecord
        return view
    }

    func updateNSView(_ view: HotKeyField, context: Context) {
        view.onRecord = onRecord
        view.label = enabled ? HotKeyLabel.describe(code: code, modifiers: modifiers) : "Off"
    }
}

private final class HotKeyField: NSView {
    var onRecord: ((Int, Int) -> Void)?
    var label = "Control-Option-W" {
        didSet {
            if !recording { button.title = label }
        }
    }

    private let button = NSButton()
    private var recording = false
    private var monitor: Any?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        button.title = label
        button.bezelStyle = .rounded
        button.target = self
        button.action = #selector(start)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }

    @objc private func start() {
        recording = true
        button.title = "Press a shortcut"
        window?.makeFirstResponder(self)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
    }

    override var intrinsicContentSize: NSSize {
        let size = button.intrinsicContentSize
        return NSSize(width: size.width, height: max(size.height, 22))
    }

    override var acceptsFirstResponder: Bool { true }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard recording else { return event }
        if event.keyCode == 53 {
            stop()
            return nil
        }
        let carbon = Self.carbon(event.modifierFlags)
        guard carbon != 0 else { return nil }
        let recorded = (Int(event.keyCode), carbon)
        stop()
        onRecord?(recorded.0, recorded.1)
        return nil
    }

    private func stop() {
        recording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        button.title = label
    }

    private static func carbon(_ flags: NSEvent.ModifierFlags) -> Int {
        var value = 0
        if flags.contains(.control) { value |= 0x1000 }
        if flags.contains(.option) { value |= 0x0800 }
        if flags.contains(.shift) { value |= 0x0200 }
        if flags.contains(.command) { value |= 0x0100 }
        return value
    }
}
