import SwiftUI
import WakeBridgeCore

private enum EditorRoute: Identifiable {
    case add
    case edit(Device)

    var id: String {
        switch self {
        case .add:
            return "add"
        case .edit(let device):
            return device.id.uuidString
        }
    }
}

struct MainWindowView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editor: EditorRoute?
    @State private var pendingDelete: Device?
    @State private var selection: UUID?

    var body: some View {
        VStack(spacing: 0) {
            header
            if let issue = model.hostKeyIssue {
                hostKeyBanner(issue)
            }
            Divider()
            if model.devices.isEmpty {
                emptyState
            } else {
                deviceList
            }
            if let saveError = model.saveError {
                Divider()
                Text(saveError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(item: $editor) { route in
            switch route {
            case .add:
                DeviceEditorView(device: nil, title: "Add Device") { device in
                    model.addDevice(device)
                    editor = nil
                } onCancel: {
                    editor = nil
                }
            case .edit(let device):
                DeviceEditorView(device: device, title: "Edit Device") { updated in
                    model.updateDevice(updated)
                    editor = nil
                } onCancel: {
                    editor = nil
                }
            }
        }
        .confirmationDialog(
            "Remove \(pendingDelete?.name ?? "this device")?",
            isPresented: deletePresented,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let pendingDelete {
                    model.removeDevice(pendingDelete.id)
                    if selection == pendingDelete.id {
                        selection = nil
                    }
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDelete = nil
            }
        } message: {
            Text("Removes it from WakeBridge. The computer is left as it is.")
        }
    }

    private var deletePresented: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Devices")
                    .font(.title2.weight(.semibold))
                Text(model.bridgeAddress)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button("Refresh") {
                model.refreshAllQuietly()
            }
            .help("Checks which computers are on. Does not wake them.")
            .disabled(model.devices.isEmpty)
            Button("Add Device") {
                editor = .add
            }
            .help("Add a computer for the bridge to wake.")
            .keyboardShortcut("n", modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func hostKeyBanner(_ issue: HostKeyIssue) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "key")
                .foregroundStyle(.orange)
            Text(issue == .changed
                 ? SSHFailureFormatting.hostKeyChanged
                 : SSHFailureFormatting.unknownHostKey)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(issue == .changed ? "Trust new key" : "Trust host key") {
                model.trustBridge(replaceExisting: issue == .changed)
            }
            .help(issue == .changed
                  ? "Trust this only if you expected the change, for example after reinstalling the bridge."
                  : "Saves this bridge's identity so later connections are allowed.")
            .disabled(model.connectionTest == .running)
            Button("Settings") {
                model.section = .settings
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "bolt.horizontal.circle")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("No computers yet")
                .font(.headline)
            Text("The bridge stays on and wakes the other computers. Set it in Settings, then add a computer here.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var deviceList: some View {
        List(selection: $selection) {
            ForEach(model.devices) { device in
                DeviceListRow(
                    device: device,
                    phase: model.phase(for: device.id),
                    isFavorite: model.favoriteDevice?.id == device.id,
                    onFavorite: { model.setFavorite(device.id) },
                    onWake: {
                        if model.phase(for: device.id).isWorking {
                            model.stop(device.id)
                        } else {
                            model.wake(device)
                        }
                    },
                    onEdit: { editor = .edit(device) },
                    onDelete: { pendingDelete = device }
                )
                .tag(device.id)
                .contextMenu {
                    Button(model.favoriteDevice?.id == device.id ? "Favorite" : "Set as Favorite") {
                        model.setFavorite(device.id)
                    }
                    Button(model.phase(for: device.id).isWorking ? "Stop" : "Wake") {
                        if model.phase(for: device.id).isWorking {
                            model.stop(device.id)
                        } else {
                            model.wake(device)
                        }
                    }
                    Button("Edit") { editor = .edit(device) }
                    Divider()
                    Button("Remove", role: .destructive) { pendingDelete = device }
                }
            }
            .onMove(perform: model.moveDevices)
        }
        .listStyle(.inset)
        .onDeleteCommand {
            guard let selection, let device = model.devices.first(where: { $0.id == selection }) else { return }
            pendingDelete = device
        }
    }
}

private struct DeviceListRow: View {
    var device: Device
    var phase: DevicePhase
    var isFavorite: Bool
    var onFavorite: () -> Void
    var onWake: () -> Void
    var onEdit: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            StatusDot(phase: phase)
            Button(action: onFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(isFavorite ? AnyShapeStyle(ShrimpGradient.fill) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.borderless)
            .help(isFavorite ? "The menu and the shortcut wake this computer." : "Set as the favorite.")
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .font(.headline)
                Text("\(device.ipAddress)  ·  \(device.macAddress)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if !device.includeInWakeAll {
                    Text("Excluded from Wake All")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(phase.detail)
                    .font(.caption)
                    .foregroundStyle(detailColor)
            }
            Spacer(minLength: 12)
            Button(phase.isWorking ? "Stop" : "Wake", action: onWake)
                .help(phase.isWorking
                      ? "Stops waiting. A wake packet may already have been sent."
                      : "Wakes this computer, then waits until it answers.")
            Button("Edit", action: onEdit)
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Remove \(device.name)")
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var detailColor: Color {
        if phase.isFailed { return Color(nsColor: .systemRed) }
        if phase.isWorking { return .orange }
        return .secondary
    }
}

enum ShrimpGradient {
    static let fill = LinearGradient(
        stops: [
            .init(color: Color(red: 133.0 / 255, green: 89.0 / 255, blue: 165.0 / 255), location: 0),
            .init(color: Color(red: 89.0 / 255, green: 165.0 / 255, blue: 154.0 / 255), location: 0.55),
            .init(color: Color(red: 95.0 / 255, green: 63.0 / 255, blue: 120.0 / 255), location: 1)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
