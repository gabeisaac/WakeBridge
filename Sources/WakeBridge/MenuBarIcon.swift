import AppKit
import SwiftUI
import WakeBridgeCore

enum MenuBarStatus: Equatable {
    case idle
    case working
    case failed
}

struct MenuBarIcon: View {
    var status: MenuBarStatus

    var body: some View {
        Image(nsImage: Self.image(for: status))
            .accessibilityLabel(label)
    }

    private var label: String {
        switch status {
        case .idle:
            return "WakeBridge"
        case .working:
            return "WakeBridge, waking"
        case .failed:
            return "WakeBridge, a device needs attention"
        }
    }

    static func image(for status: MenuBarStatus) -> NSImage {
        let base = NSImage(
            systemSymbolName: "bolt.horizontal.circle",
            accessibilityDescription: "WakeBridge"
        ) ?? NSImage()
        var configuration = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
        switch status {
        case .idle:
            break
        case .working:
            configuration = configuration.applying(
                NSImage.SymbolConfiguration(paletteColors: [.systemOrange])
            )
        case .failed:
            configuration = configuration.applying(
                NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            )
        }
        let image = base.withSymbolConfiguration(configuration) ?? base
        image.isTemplate = status == .idle
        return image
    }
}
