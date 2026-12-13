import AppKit
import SwiftUI
import WakeBridgeCore

struct MenuBarContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
                .padding(.vertical, 4)
            deviceSection
            Divider()
                .padding(.vertical, 4)
            MenuRow(title: "Wake All", systemImage: "bolt.fill", isEnabled: !model.wakeAllTargets.isEmpty, helpText: "Wakes every computer included in Wake All.") {
                model.wakeAll()
            }
            MenuRow(title: "Refresh Status", systemImage: "arrow.clockwise", isEnabled: !model.devices.isEmpty, busy: model.isRefreshing, helpText: "Checks which computers are on. Does not wake them.") {
                model.refreshAllQuietly()
            }
            Divider()
                .padding(.vertical, 4)
            MenuRow(title: "Open WakeBridge…", systemImage: "macwindow") {
                WindowPresenter.shared.show(.devices, model: model)
            }
            if model.hostKeyIssue != nil {
                MenuRow(title: "Trust bridge host key", systemImage: "key") {
                    model.trustBridge(replaceExisting: model.hostKeyIssue == .changed)
                    WindowPresenter.shared.show(.settings, model: model)
                }
            }
            MenuRow(title: "Settings…", systemImage: "gearshape") {
                WindowPresenter.shared.show(.settings, model: model)
            }
            MenuRow(title: "Quit", systemImage: "power") {
                AppTermination.quit()
            }
        }
        .padding(.vertical, 6)
        .frame(width: 320)
        .preferredColorScheme(model.interfaceScheme)
        .onAppear { model.menuDidOpen() }
        .onDisappear { model.menuDidClose() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Button {
                    GuideRequest.shared.isPresented = true
                    WindowPresenter.shared.show(model.section, model: model)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "bolt.horizontal.circle")
                            .font(.system(size: 16, weight: .medium))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("WakeBridge")
                                .font(.system(size: 16, weight: .semibold))
                                .italic()
                            Text(model.bridgeAddress)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("WakeBridge")
                .accessibilityHint("About and how to use WakeBridge")
                Spacer(minLength: 8)
                UpdateOfferButton(placement: .menu)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            Text(model.menuHint)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
        }
    }

    private var deviceSection: some View {
        Group {
            if model.devices.isEmpty {
                Text("No computers yet")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(model.devices) { device in
                            let phase = model.phase(for: device.id)
                            MenuRow(
                                title: device.name,
                                note: BridgeList.showsChooser(model.bridges) ? model.bridge(for: device)?.title : nil,
                                subtitle: phase.detail,
                                phase: phase,
                                icon: device.icon
                            ) {
                                if phase.isWorking {
                                    model.stop(device.id)
                                } else {
                                    model.wake(device)
                                }
                            }
                            .help(phase.isWorking
                                  ? "Stops waiting. A wake packet may already have been sent."
                                  : "\(device.ipAddress) · \(device.macAddress)")
                            .accessibilityHint(phase.isWorking ? "Stops waiting" : "Wakes this device")
                        }
                    }
                    .padding(.horizontal, 4)
                }
                .frame(height: deviceListHeight)
            }
        }
    }

    private var deviceListHeight: CGFloat {
        let row: CGFloat = BridgeList.showsChooser(model.bridges) ? 62 : 46
        return min(CGFloat(model.devices.count) * row, 360)
    }
}

private struct HelpIfPresent: ViewModifier {
    var text: String

    func body(content: Content) -> some View {
        if text.isEmpty {
            content
        } else {
            content.help(text)
        }
    }
}

private struct MenuRow: View {
    var title: String
    var note: String? = nil
    var subtitle: String?
    var systemImage: String?
    var phase: DevicePhase?
    var icon: String? = nil
    var isEnabled: Bool = true
    var busy: Bool = false
    var helpText: String = ""
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 8) {
                if let phase {
                    StatusDot(phase: phase)
                    if let icon {
                        DeviceGlyph(icon: icon, size: 13)
                    }
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 16)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13))
                        .lineLimit(1)
                    if let note {
                        Text(note)
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryColor)
                            .lineLimit(1)
                    }
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryColor)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if busy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(highlighted ? Color(nsColor: .selectedContentBackgroundColor) : Color.clear)
            )
            .foregroundStyle(primaryColor)
        }
        .buttonStyle(.plain)
        .modifier(HelpIfPresent(text: helpText))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .onHover { hovering = $0 }
        .accessibilityLabel(accessibilityText)
    }

    private var highlighted: Bool {
        hovering && isEnabled
    }

    private var primaryColor: Color {
        highlighted ? Color(nsColor: .selectedMenuItemTextColor) : .primary
    }

    private var secondaryColor: Color {
        if highlighted {
            return Color(nsColor: .selectedMenuItemTextColor).opacity(0.85)
        }
        if phase?.isFailed == true {
            return Color(nsColor: .systemRed)
        }
        if phase?.isWorking == true {
            return .orange
        }
        return .secondary
    }

    private var accessibilityText: String {
        if let phase {
            return "\(title), \(phase.accessibilityLabel), \(phase.detail)"
        }
        return title
    }
}
