import SwiftUI
import WakeBridgeCore

private enum EditorRoute: Identifiable {
    case edit(Device)

    var id: String {
        deviceID.uuidString
    }

    var deviceID: UUID {
        switch self {
        case .edit(let device):
            return device.id
        }
    }
}

struct MainWindowView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editor: EditorRoute?
    @State private var pendingDelete: Device?
    @State private var selection: UUID?
    @State private var iconDevice: Device?

    var body: some View {
        VStack(spacing: 0) {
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
            case .edit(let device):
                DeviceEditorView(device: device, title: "Edit Device") { updated in
                    model.updateDevice(updated)
                    editor = nil
                } onCancel: {
                    editor = nil
                }
            }
        }
        .sheet(item: $iconDevice) { device in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Icon")
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Button("Cancel") { iconDevice = nil }
                        .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                DeviceIconPicker(selected: device.icon) { picked in
                    var copy = device
                    copy.icon = picked.rawValue
                    model.updateDevice(copy)
                    iconDevice = nil
                }
            }
            .frame(width: 460, height: 480)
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
                    bridgeName: BridgeList.showsChooser(model.bridges) ? model.bridge(for: device)?.title : nil,
                    phase: model.phase(for: device.id),
                    isFavorite: model.favoriteDevice?.id == device.id,
                    onFavorite: { model.setFavorite(device.id) },
                    onChangeIcon: { iconDevice = device },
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
    var bridgeName: String?
    var phase: DevicePhase
    var isFavorite: Bool
    var onFavorite: () -> Void
    var onChangeIcon: () -> Void
    var onWake: () -> Void
    var onEdit: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            StatusDot(phase: phase)
            Button(action: onChangeIcon) {
                DeviceIconTile(icon: device.icon, size: 14)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.borderless)
            .help("Change icon")
            .accessibilityLabel("Change icon")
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
                if let bridgeName {
                    Text(bridgeName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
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
        .accessibilityElement(children: .contain)
    }

    private var detailColor: Color {
        if phase.isFailed { return Color(nsColor: .systemRed) }
        if phase.isWorking { return .orange }
        return .secondary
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
