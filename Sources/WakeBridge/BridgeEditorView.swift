import SwiftUI
import WakeBridgeCore

struct BridgeEditorView: View {
    @EnvironmentObject private var model: AppModel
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(draft.title == "Bridge not set" ? "Add Bridge" : draft.title)
                    .font(.title2.weight(.semibold))
                field("Name", text: $draft.name, prompt: "Home", caption: "Optional. The computer list uses this when you have more than one bridge.")
                field("Host", text: $draft.host, prompt: "bridge.example", caption: "The computer you leave on. A Tailscale name or a local IP both work.")
                field("SSH user", text: $draft.sshUser, prompt: "wake", caption: "The account on the bridge. It needs permission to send wake packets.")
                SecureField("SSH password", text: $password)
                HStack(spacing: 10) {
                    Button("Connect") { connect() }
                        .disabled(model.connectionTest == .running || !canConnect)
                    if model.connectionTest == .running {
                        ProgressView().controlSize(.small)
                    }
                }
                Text("A password is used once to create a login key and is not saved. If wakeonlan is missing, Connect installs it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                connectionResult
                if let saveError = model.saveError {
                    Text(saveError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Stepper(value: $draft.sshPort, in: 1...65535) {
                    Text("SSH port: \(draft.sshPort)")
                }
                Stepper(value: $draft.connectTimeoutSeconds, in: 3...60) {
                    Text("Connect timeout: \(draft.connectTimeoutSeconds) seconds")
                }
                if !Validation.trimmed(draft.sshKeyPath).isEmpty {
                    Button("Forget bridge login") { model.forgetLogin(on: draft) }
                        .disabled(model.connectionTest == .running)
                }
                HStack {
                    if model.bridges.contains(where: { $0.id == draft.id }) {
                        Button("Remove", role: .destructive) { showRemove = true }
                    }
                    Spacer()
                    Button("Cancel") { cancel() }
                        .keyboardShortcut(.cancelAction)
                    Button("Save") { save() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canConnect)
                }
            }
            .padding(20)
        }
        .frame(width: 480, height: 560)
        .onChange(of: model.bridges) { bridges in
            if let fresh = bridges.first(where: { $0.id == draft.id }) {
                draft.sshKeyPath = fresh.sshKeyPath
            }
        }
        .confirmationDialog(
            BridgeList.removalTitle(name: draft.title, computers: model.computers(on: draft.id)),
            isPresented: $showRemove,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                model.removeBridge(draft.id)
                model.bridgeToEdit = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(BridgeList.removalDetail)
        }
    }

    private var canConnect: Bool {
        Validation.hostMessage(draft.host) == nil && Validation.userMessage(draft.sshUser) == nil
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

    private func connect() {
        let entered = password
        password = ""
        model.updateBridge(draft)
        guard model.saveError == nil else { return }
        if entered.isEmpty {
            model.testConnection(on: draft)
        } else {
            model.connectBridge(draft, password: entered)
        }
    }

    private func save() {
        model.updateBridge(draft)
        if model.saveError == nil {
            model.bridgeToEdit = nil
        }
    }

    private func cancel() {
        if startedEmpty, model.computers(on: draft.id) == 0 {
            let savedHost = Validation.trimmed(model.bridges.first { $0.id == draft.id }?.host ?? "")
            if savedHost.isEmpty {
                model.removeBridge(draft.id)
            }
        }
        model.bridgeToEdit = nil
    }

    private func field(_ title: String, text: Binding<String>, prompt: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            TextField(prompt, text: text)
                .textFieldStyle(.roundedBorder)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
