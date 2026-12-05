import SwiftUI

public struct DeviceGlyph: View {
    public var icon: String
    public var size: CGFloat

    public init(icon: String, size: CGFloat = 16) {
        self.icon = icon
        self.size = size
    }

    public var body: some View {
        let resolved = DeviceIcon.resolve(icon)
        Group {
            if resolved == .linux {
                LinuxMark()
            } else if resolved == .windows {
                WindowsMark()
            } else {
                Image(systemName: resolved.rawValue)
                    .font(.system(size: size))
            }
        }
        .frame(width: size + 8, height: size + 8)
        .accessibilityHidden(true)
    }
}

public struct DeviceIconTile: View {
    public var icon: String
    public var size: CGFloat

    public init(icon: String, size: CGFloat) {
        self.icon = icon
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.38, style: .continuous)
                .fill(Self.gradient.opacity(0.18))
            DeviceGlyph(icon: icon, size: size)
                .foregroundStyle(Self.gradient)
        }
    }

    private static let gradient = LinearGradient(
        stops: [
            .init(color: Color(red: 0x85 / 255, green: 0x59 / 255, blue: 0xA5 / 255), location: 0.10),
            .init(color: Color(red: 0x59 / 255, green: 0xA5 / 255, blue: 0x9A / 255), location: 0.90)
        ],
        startPoint: .leading,
        endPoint: .trailing
    )
}

public struct DeviceIconPicker: View {
    public var selected: String
    public var onPick: (DeviceIcon) -> Void

    private let columns = [GridItem(.adaptive(minimum: 76), spacing: 8)]

    public init(selected: String, onPick: @escaping (DeviceIcon) -> Void) {
        self.selected = selected
        self.onPick = onPick
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(DeviceIcon.Group.allCases, id: \.self) { group in
                    Text(group.rawValue)
                        .font(.headline)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(DeviceIcon.allCases.filter { $0.group == group }) { icon in
                            Button {
                                onPick(icon)
                            } label: {
                                VStack(spacing: 4) {
                                    DeviceGlyph(icon: icon.rawValue, size: 18)
                                        .frame(height: 26)
                                    Text(icon.title)
                                        .font(.caption2)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(icon == DeviceIcon.resolve(selected)
                                              ? Color.accentColor.opacity(0.18)
                                              : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                            .help(icon.title)
                        }
                    }
                }
            }
            .padding(16)
        }
        #if os(iOS)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #else
        .frame(width: 440, height: 420)
        #endif
    }
}

private struct WindowsMark: View {
    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 1) { pane; pane }
            HStack(spacing: 1) { pane; pane }
        }
        .padding(1)
    }

    private var pane: some View {
        RoundedRectangle(cornerRadius: 1, style: .continuous)
    }
}

private struct LinuxMark: View {
    var body: some View {
        Canvas { context, size in
            var body = Path()
            body.addEllipse(in: CGRect(x: size.width * 0.18, y: size.height * 0.34, width: size.width * 0.64, height: size.height * 0.6))
            var head = Path()
            head.addEllipse(in: CGRect(x: size.width * 0.26, y: size.height * 0.04, width: size.width * 0.48, height: size.height * 0.48))
            var beak = Path()
            beak.addEllipse(in: CGRect(x: size.width * 0.64, y: size.height * 0.2, width: size.width * 0.24, height: size.height * 0.14))
            context.fill(body, with: .foreground)
            context.fill(head, with: .foreground)
            context.fill(beak, with: .foreground)
        }
    }
}
