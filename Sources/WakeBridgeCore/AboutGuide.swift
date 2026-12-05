import SwiftUI

public struct AboutGuide: View {
    @Environment(\.dismiss) private var dismiss
    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    credit
                    Text("How to use WakeBridge")
                        .font(.title3.weight(.semibold))
                    ForEach(GuideCopy.sections) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(section.title)
                                .font(.headline)
                            Text(section.body)
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .textSelection(.enabled)
                .padding(24)
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("About WakeBridge")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        #if os(macOS)
                        .keyboardShortcut(.cancelAction)
                        #endif
                }
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #endif
        #if os(macOS)
        .frame(width: 480, height: 560)
        #endif
    }

    private var credit: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ShrimpMark()
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 38)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shrimpweb")
                        .font(.custom("Futura-Medium", size: 18))
                    Text("Design. Hosting. Support.")
                        .font(.custom("Futura", size: 11))
                        .foregroundStyle(.secondary)
                        .tracking(0.3)
                    Link(destination: URL(string: "https://shrimpweb.com")!) {
                        Text("shrimpweb.com")
                            .font(.custom("Futura", size: 12))
                            .underline()
                    }
                    .tint(.secondary)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("shrimpweb.com")
                }
            }
            Text("WakeBridge was made by Gabe Isaac under the name of Shrimpweb.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
        }
    }
}

private struct GuideSection: Identifiable {
    var title: String
    var body: String
    var id: String { title }
}

private enum GuideCopy {
    static var sections: [GuideSection] {
        #if os(macOS)
        mac
        #else
        phone
        #endif
    }

    static let mac: [GuideSection] =         [
            GuideSection(title: "The bridge", body: "WakeBridge turns a computer on from the menu bar or this window. A Linux machine that stays on is the bridge. It sends the wake signal, then WakeBridge watches until that computer comes online.\n\nThe computers you wake are separate from the bridge. They need Wake-on-LAN turned on in their firmware, and they need to be on the same network as the bridge."),
            GuideSection(title: "Connect", body: "Open Settings and choose Connect. The password is used once to install a login key and is not saved. Later wakes use the key. If the bridge is missing wakeonlan, Connect installs it.\n\nIf WakeBridge asks to trust the bridge, that saves its identity so later connections are allowed. Replace the saved identity only if you changed the bridge on purpose, for example after reinstalling it."),
            GuideSection(title: "Waking", body: "Wake sends the signal to one computer and waits until it comes online. Stop ends the wait. A wake packet may already have been sent. Wake All wakes every computer included in Wake All. A computer with Include in Wake All turned off still has its own Wake button.\n\nStar a favorite. Control-Option-W wakes that one from anywhere, or the first computer if none is starred. Change or clear the shortcut in Settings. Right-click the menu bar icon wakes every included computer, unless Settings is set to wake the favorite instead. Ask before Wake All is on unless you turn it off. That question also covers a right-click that wakes every included computer."),
            GuideSection(title: "The dots", body: "Grey means WakeBridge has not checked yet. Orange means a wake is in progress. Green means the computer is online. Red means the wake failed.\n\nRefresh checks which computers are on and does not wake them. Opening the menu does not contact the bridge unless Check devices when the menu opens is on. That check does not send a wake packet, but some computers turn on when they see this traffic."),
            GuideSection(title: "The menu bar", body: "Closing the window leaves WakeBridge running. Quit in the menu is what actually quits. Launch at login starts it with the window closed. The menu bar icon stays quiet when a computer is offline unless you turn that on in Settings.\n\nmacOS notifies you when a computer comes online or a wake fails. A computer that was already on stays quiet unless Notify if already on is turned on."),
            GuideSection(title: "Open when online", body: "In a computer's settings, Open when online is optional. After a wake finds that computer newly online, this Mac opens the address. A web, VNC, remote desktop, SSH, or Moonlight address works. A status check does not open it."),
            GuideSection(title: "Another network", body: "Add another bridge when a computer is on a different network. Each computer wakes through the bridge that can reach it. The first wake fills in the broadcast address from the bridge. An address you change is kept. Lock keeps an address even when it is still the default."),
            GuideSection(title: "The iPhone", body: "The iPhone keeps its own list and its own key. Add the computers again there. The phone has to be on Tailscale, or on the same network as the bridge, before Connect will work. Keep WakeBridge open while a wake is waiting. Refresh on the phone checks status and does not wake them."),
            GuideSection(title: "Updates, export, and appearance", body: "WakeBridge checks when it opens and once a day if it stays open. A newer release puts Update on the title bar and at the top of the menu. The button asks first, then downloads, installs, and restarts.\n\nExport saves the computers and the bridges. The login keys stay on this Mac. Import adds to the list or replaces it. A file that contains a private key is refused. Appearance follows the Mac, or you can choose Light or Dark in Settings."),
        ]

    static let phone: [GuideSection] =         [
            GuideSection(title: "The bridge", body: "WakeBridge turns a computer on from this iPhone. A Linux machine that stays on is the bridge. It sends the wake signal, then WakeBridge watches until that computer comes online.\n\nThe computers you wake are separate from the bridge. They need Wake-on-LAN turned on in their firmware, and they need to be on the same network as the bridge. The list stays on this iPhone."),
            GuideSection(title: "Connect", body: "Open Settings and choose Connect. The password is used once to install a login key and is not saved. Later wakes use the key. If the bridge is missing wakeonlan, Connect installs it. Connect over Tailscale, or from the same network as the bridge.\n\nIf WakeBridge asks to trust the bridge, that saves its identity. Replace the saved identity only if you changed the bridge on purpose. Use port 22 unless the bridge listens on another port."),
            GuideSection(title: "Waking", body: "Wake on a row sends the signal and waits. Stop ends the wait. A wake packet may already have been sent. Keep WakeBridge open while a wake is waiting. Leaving the app can drop a wait that has not finished.\n\nWake All, in the title bar, wakes every computer included in Wake All. Turn Include in Wake All off to leave a computer out of that. Its own Wake button still works. Ask before Wake All covers the whole set, including a single computer.\n\nThe star marks a favorite. Swipe a row to edit or remove it. Removing it from WakeBridge leaves the computer as it is."),
            GuideSection(title: "The dots", body: "Grey means WakeBridge has not checked yet. Orange means a wake is in progress. Green means the computer is online. Red means the wake failed.\n\nRefresh, in the title bar, checks which computers are on and does not wake them."),
            GuideSection(title: "After it comes online", body: "WakeBridge can notify you when a computer comes online or a wake fails. A computer that was already on stays quiet unless Notify if already on is turned on.\n\nOpen when online is optional, in that computer's settings. After a wake finds it newly online, Open appears on the row. A web, VNC, remote desktop, SSH, or Moonlight address works. A status check does not offer it."),
            GuideSection(title: "Another network", body: "Add another bridge when a computer is on a different network. Each computer wakes through the bridge that can reach it. The first wake fills in the broadcast address from the bridge. An address you change is kept. Lock keeps an address even when it is still the default."),
            GuideSection(title: "This iPhone and a Mac", body: "The Mac keeps its own list and its own key. Add the computers again on each one. Export saves the computers and the bridges. The login keys stay on this iPhone. Import adds to the list or replaces it. A file that contains a private key is refused."),
            GuideSection(title: "Updates and appearance", body: "Updates come from Shrimpweb Repo in AltStore or SideStore. Appearance follows the iPhone, or you can choose Light or Dark in Settings."),
        ]
}

private struct ShrimpMark: View {
    var body: some View {
        Canvas { context, size in
            context.fill(ShrimpLogo.path(in: CGRect(origin: .zero, size: size)), with: .foreground)
        }
    }
}

/// The Shrimpweb shrimp, traced from the logo and tinted with the current foreground.
private enum ShrimpLogo {
    static let viewWidth: CGFloat = 170.6
    static let viewHeight: CGFloat = 186.16

    static func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / viewWidth, rect.height / viewHeight)
        let dx = rect.minX + (rect.width - viewWidth * scale) / 2
        let dy = rect.minY + (rect.height - viewHeight * scale) / 2
        let transform = CGAffineTransform(scaleX: scale, y: scale)
            .concatenating(CGAffineTransform(translationX: dx, y: dy))
        var combined = Path()
        for source in sources {
            combined.addPath(parse(source).applying(transform))
        }
        return combined
    }

    private static func parse(_ source: String) -> Path {
        let chars = Array(source)
        var index = 0
        var command: Character?
        var path = Path()
        var cx: CGFloat = 0
        var cy: CGFloat = 0
        var startX: CGFloat = 0
        var startY: CGFloat = 0

        func skip() {
            while index < chars.count, chars[index] == " " || chars[index] == "," || chars[index] == "\n" || chars[index] == "\t" {
                index += 1
            }
        }

        func number() -> CGFloat? {
            skip()
            guard index < chars.count else { return nil }
            let start = index
            if chars[index] == "+" || chars[index] == "-" { index += 1 }
            var sawDigit = false
            var sawDot = false
            while index < chars.count {
                let character = chars[index]
                if character >= "0" && character <= "9" {
                    sawDigit = true
                    index += 1
                } else if character == ".", !sawDot {
                    sawDot = true
                    index += 1
                } else {
                    break
                }
            }
            guard sawDigit, let value = Double(String(chars[start..<index])) else {
                index = start
                return nil
            }
            return CGFloat(value)
        }

        let commands: Set<Character> = ["M", "L", "l", "H", "V", "v", "c", "Z", "z"]
        while true {
            skip()
            if index >= chars.count { break }
            if commands.contains(chars[index]) {
                command = chars[index]
                index += 1
            }
            guard let current = command else { break }
            switch current {
            case "Z", "z":
                path.closeSubpath()
                cx = startX
                cy = startY
            case "M":
                guard let x = number(), let y = number() else { return path }
                path.move(to: CGPoint(x: x, y: y))
                cx = x
                cy = y
                startX = x
                startY = y
                command = "L"
            case "L":
                guard let x = number(), let y = number() else { return path }
                path.addLine(to: CGPoint(x: x, y: y))
                cx = x
                cy = y
            case "l":
                guard let x = number(), let y = number() else { return path }
                cx += x
                cy += y
                path.addLine(to: CGPoint(x: cx, y: cy))
            case "H":
                guard let x = number() else { return path }
                cx = x
                path.addLine(to: CGPoint(x: cx, y: cy))
            case "V":
                guard let y = number() else { return path }
                cy = y
                path.addLine(to: CGPoint(x: cx, y: cy))
            case "v":
                guard let y = number() else { return path }
                cy += y
                path.addLine(to: CGPoint(x: cx, y: cy))
            case "c":
                guard let x1 = number(), let y1 = number(), let x2 = number(), let y2 = number(), let x = number(), let y = number() else {
                    return path
                }
                let control1 = CGPoint(x: cx + x1, y: cy + y1)
                let control2 = CGPoint(x: cx + x2, y: cy + y2)
                cx += x
                cy += y
                path.addCurve(to: CGPoint(x: cx, y: cy), control1: control1, control2: control2)
            default:
                return path
            }
        }
        return path
    }
}

private extension ShrimpLogo {
    static let sources = [
        "M146.84,78.19c-2.93,11.37-13.52,20.13-25.11,21.52-12.79,1.54-27.36-.75-40.26.26-18.09,1.42-23.05,26.22-7.76,35.35,6.87,4.1,11.72,1.98,18.78,2.8,1.98.23,3.04,1.23,4.58,2.29l37.58-16.53c4.87-1.62,10.68,2.64,11.22,7.62,1.11,10.24-8.43,20.27-17.51,23.5,9.08,2.87,18.8,13.44,17.48,23.48-.7,5.32-7.22,9.02-12.21,7.21-12.04-4.8-24.05-9.67-35.87-14.99-.74-.14-.77.62-1.18.96-1.29,1.08-3.38,2.18-5.06,2.37-6.62.77-14.56-.53-21.32.04-53.64-1.58-87.18-58.5-61.29-106.39,11.53-21.34,34.61-36.97,59.13-38.21,16.77-.85,34.24.66,51.09,0,14.25.83,26.32,10.95,28.51,25.19.51.72,3.75-.49,4.51-.79,19.13-7.42,15.47-35.51-5.45-36.88H45.76c-6.17.16-14.99-7.01-14.99-13.3V0l5.28.24c-.63,5.67,3.24,10.37,8.78,11.24l102.12.02c28.46,1.87,32.15,41.79,4.43,48.09-1.14.26-2.48.21-3.36.72v11.87M66.71,69.08c-.89,6.31.11,12.29,5.33,16.37,2.81,2.2,3.13,1.04,6.13.65,13.37-1.75,28.02.44,41.46-.5,7.42-.52,13.01-7.38,13.53-14.52.86-11.69.68-25.11-13.79-26.97-30.01,1.91-60.46-7.29-85.11,14.39-31.37,27.6-23.48,82.08,16.53,96.86,1.95.72,6.71,2.4,8.58,2.1,3-.48,8.18-5.74,8.79-8.8-9.08-4.2-15.62-12.47-17.78-22.26-2.96-.39-5.72-.56-8.63-1.32-1.01-.26-5.99-1.9-6.31-2.57-.35-.72,1.63-3.67,1.97-4.57,3.95,1.23,7.88,2.59,12.09,2.56.45-.33.17-3.31.23-4.09.38-4.65,1.92-9.33,4.07-13.43-6.78-2.23-12.98-7.03-15.84-13.64.8-.26,4.29-2.88,4.79-2.52,1.43,3.61,4.44,6.71,7.77,8.66,1.23.72,5.69,2.83,6.88,2.24.15-.08,1.79-2.1,2.27-2.53,2.38-2.16,5.13-3.86,7.8-5.63-.98-1.25-2.18-2.32-3.07-3.64-3.57-5.26-4.3-11.94-2.92-18.06l5.24,1.23ZM85.44,159.08v-5.99c-.94-.7-2.51-.26-3.71-.36-2.75-.23-5.5-.84-8.13-1.65-1.59,2.98-3.65,5.51-5.9,8,.99.08,2,.32,2.99.37,3.69.19,10.42.41,13.93,0,.35-.04.62-.03.83-.37Z",
        "M115.84,52.09c4.52-.4,8.24,4.28,6.88,8.57-1.86,5.84-10.17,6.12-12.39.4-1.6-4.14,1.05-8.58,5.51-8.97Z",
        "M141.73,71.67c.44-.78,4.28-.31,5.17-.19,22.65,3.03,23.4,30.12.28,35.7l-75.54,14.45c-6.91,1.13,0,0-12.54,1.94l-1.85.23,1.66,5.8c12.64-2.58,6.41-1.67,12.64-2.58l76.85-14.71c31.46-7.61,28.71-45.8-3.35-46-1.31,0-2.8.32-3.88.02"
    ]
}
