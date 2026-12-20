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

    /// Fills the menu bar slot, with a small margin so the circle is not clipped.
    static func image(for status: MenuBarStatus, angle: CGFloat = 0, side: CGFloat = 22) -> NSImage {
        let side = max(side, 16)
        let symbol = symbol(for: status, pointSize: side)
        let canvas = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let symbolSize = symbol.size
            guard symbolSize.width > 0, symbolSize.height > 0 else { return false }
            let maxSide = max(side - 4, 12)
            let scale = min(maxSide / symbolSize.width, maxSide / symbolSize.height)
            let draw = NSSize(width: symbolSize.width * scale, height: symbolSize.height * scale)
            NSGraphicsContext.saveGraphicsState()
            if angle != 0 {
                let transform = NSAffineTransform()
                transform.translateX(by: side / 2, yBy: side / 2)
                transform.rotate(byDegrees: angle)
                transform.translateX(by: -side / 2, yBy: -side / 2)
                transform.concat()
            }
            symbol.draw(
                in: NSRect(
                    x: (side - draw.width) / 2,
                    y: (side - draw.height) / 2,
                    width: draw.width,
                    height: draw.height
                ),
                from: .zero,
                operation: .sourceOver,
                fraction: 1
            )
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        canvas.isTemplate = status == .idle
        canvas.accessibilityDescription = label(for: status)
        return canvas
    }

    private static func label(for status: MenuBarStatus) -> String {
        switch status {
        case .idle:
            return "WakeBridge"
        case .working:
            return "WakeBridge, checking"
        case .failed:
            return "WakeBridge, a device needs attention"
        }
    }

    private static func symbol(for status: MenuBarStatus, pointSize: CGFloat) -> NSImage {
        let base = NSImage(
            systemSymbolName: "bolt.horizontal.circle",
            accessibilityDescription: "WakeBridge"
        ) ?? NSImage()
        var configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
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
