import AppKit
import Combine
import SwiftUI
import WakeBridgeCore

extension AppAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// Light and Dark are fixed. System uses the appearance chosen in System Settings.
    var resolvedColorScheme: ColorScheme {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system:
            let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") ?? ""
            return style.caseInsensitiveCompare("Dark") == .orderedSame ? .dark : .light
        }
    }

    var nsAppearance: NSAppearance? {
        let name: NSAppearance.Name = resolvedColorScheme == .dark ? .darkAqua : .aqua
        return NSAppearance(named: name)
    }
}

@MainActor
enum AppearanceController {
    static func apply(_ appearance: AppAppearance) {
        let scheme = appearance.resolvedColorScheme
        // Leave the app appearance unset. Forcing it stops the help tags from appearing.
        // The window and the menu panel carry Light, Dark, or the current system appearance.
        NSApp.appearance = nil
        WindowPresenter.shared.apply(appearance.nsAppearance)
        StatusItemController.shared.apply(appearance.nsAppearance)
        if AppRuntime.model.interfaceScheme != scheme {
            AppRuntime.model.interfaceScheme = scheme
        }
    }
}

@MainActor
final class WindowPresenter: NSObject, NSWindowDelegate {
    static let shared = WindowPresenter()

    private var window: NSWindow?
    private var updaterSink: AnyCancellable?

    func show(_ section: AppSection, model: AppModel) {
        model.section = section
        StatusItemController.shared.hideMenu()
        DockPolicy.apply(showInDock: true)
        let window = self.window ?? makeWindow(model: model)
        self.window = window
        window.title = "WakeBridge"
        orderFront(window)
    }

    /// Hides the Dock icon and the window. The menu bar app keeps running.
    func dismissToMenuBar() {
        DockPolicy.apply(showInDock: false)
        guard let window, window.isVisible else { return }
        window.close()
    }

    func refreshDock() {
        DockPolicy.apply(showInDock: window?.isVisible ?? false)
    }

    func apply(_ appearance: NSAppearance?) {
        window?.appearance = appearance
    }

    func windowWillClose(_ notification: Notification) {
        DockPolicy.apply(showInDock: false)
    }

    private func makeWindow(model: AppModel) -> NSWindow {
        let root = AppWindowView().environmentObject(model)
        let window = NSWindow(contentViewController: NSHostingController(rootView: root))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.setContentSize(NSSize(width: 780, height: 700))
        window.minSize = NSSize(width: 680, height: 520)
        window.center()
        watchForUpdates()
        return window
    }

    private func orderFront(_ window: NSWindow) {
        window.makeKeyAndOrderFront(nil)
        NSApp.activateIgnoringOthers()
        installTitlebar(on: window)
        DispatchQueue.main.async {
            window.makeKeyAndOrderFront(nil)
            self.installTitlebar(on: window)
        }
    }

    /// Paints only the system title bar. The tabs and device header stay below it.
    private func installTitlebar(on window: NSWindow) {
        guard let container = titlebarContainer(for: window) else { return }
        if !container.subviews.contains(where: { $0 is TitlebarChrome }) {
            let chrome = TitlebarChrome(frame: container.bounds)
            chrome.autoresizingMask = [.width, .height]
            container.addSubview(chrome, positioned: .below, relativeTo: container.subviews.first)
        }
        installUpdateButton(in: container)
    }

    private func watchForUpdates() {
        guard updaterSink == nil else { return }
        updaterSink = MacUpdater.shared.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, let window = self.window else { return }
                self.installTitlebar(on: window)
            }
        }
    }

    /// The Update button sits on the trailing edge of the title bar, clear of the centered title.
    /// The title bar is laid out with frames, so the button is too. Constraints there get discarded.
    private func installUpdateButton(in container: NSView) {
        let host: ClearHostingView<UpdateOfferButton>
        if let existing = container.subviews.compactMap({ $0 as? ClearHostingView<UpdateOfferButton> }).first {
            host = existing
        } else {
            host = ClearHostingView(rootView: UpdateOfferButton(placement: .titlebar))
            host.translatesAutoresizingMaskIntoConstraints = true
            host.autoresizingMask = [.minXMargin, .minYMargin, .maxYMargin]
            container.addSubview(host)
        }
        host.isHidden = MacUpdater.shared.offer == nil
        guard !host.isHidden else { return }
        host.layoutSubtreeIfNeeded()
        let fitted = host.fittingSize
        let width = min(max(fitted.width, 1), max(container.bounds.width * 0.45, 1))
        let height = min(max(fitted.height, 1), max(container.bounds.height - 4, 1))
        host.setFrameSize(NSSize(width: width, height: height))
        host.setFrameOrigin(NSPoint(
            x: container.bounds.width - width - 12,
            y: (container.bounds.height - height) / 2
        ))
    }

    private func titlebarContainer(for window: NSWindow) -> NSView? {
        guard let close = window.standardWindowButton(.closeButton) else { return nil }
        let contentWidth = window.contentView?.bounds.width ?? window.frame.width
        var view: NSView? = close.superview
        while let current = view {
            let spansTheBar = current.bounds.width >= contentWidth - 8 && current.bounds.height <= 80
            if spansTheBar { return current }
            view = current.superview
        }
        return close.superview
    }
}

/// A hosting view with no filled background, so the title-bar gradient shows around the capsule.
private final class ClearHostingView<Content: View>: NSHostingView<Content> {
    override var isOpaque: Bool { false }
}

/// The window's title bar: ShrimpWeb gradient, white title, and a shallow bevel.
private final class TitlebarChrome: NSView {
    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.clip(to: bounds)

        let purple = CGColor(srgbRed: 133.0 / 255, green: 89.0 / 255, blue: 165.0 / 255, alpha: 1)
        let teal = CGColor(srgbRed: 89.0 / 255, green: 165.0 / 255, blue: 154.0 / 255, alpha: 1)
        let deep = CGColor(srgbRed: 95.0 / 255, green: 63.0 / 255, blue: 120.0 / 255, alpha: 1)
        let locations: [CGFloat] = [0, 0.55, 1]
        if let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [purple, teal, deep] as CFArray,
            locations: locations
        ) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: bounds.maxY),
                end: CGPoint(x: bounds.maxX, y: bounds.minY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        if let shine = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [
                CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22),
                CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)
            ] as CFArray,
            locations: [0, 1]
        ) {
            context.drawLinearGradient(
                shine,
                start: CGPoint(x: 0, y: bounds.maxY),
                end: CGPoint(x: 0, y: bounds.midY),
                options: []
            )
        }

        if let shade = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [
                CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.22),
                CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0)
            ] as CFArray,
            locations: [0, 1]
        ) {
            context.drawLinearGradient(
                shade,
                start: CGPoint(x: 0, y: bounds.minY),
                end: CGPoint(x: 0, y: bounds.minY + bounds.height * 0.45),
                options: []
            )
        }

        context.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
        context.setLineWidth(1)
        context.move(to: CGPoint(x: 0, y: 0.5))
        context.addLine(to: CGPoint(x: bounds.maxX, y: 0.5))
        context.strokePath()

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.4)
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 1
        let title = NSAttributedString(
            string: "WakeBridge",
            attributes: [
                .font: Self.titleFont,
                .foregroundColor: NSColor.white,
                .shadow: shadow
            ]
        )
        let titleSize = title.size()
        let iconSide: CGFloat = 15
        let gap: CGFloat = 6
        let totalWidth = iconSide + gap + titleSize.width
        let originX = (bounds.width - totalWidth) / 2
        let iconRect = NSRect(
            x: originX,
            y: (bounds.height - iconSide) / 2,
            width: iconSide,
            height: iconSide
        )
        if let symbol = NSImage(systemSymbolName: "bolt.horizontal.circle", accessibilityDescription: nil) {
            let configuration = NSImage.SymbolConfiguration(pointSize: iconSide, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
            let icon = symbol.withSymbolConfiguration(configuration) ?? symbol
            NSGraphicsContext.saveGraphicsState()
            shadow.set()
            icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
        }
        title.draw(in: NSRect(
            x: originX + iconSide + gap,
            y: (bounds.height - titleSize.height) / 2 - 0.5,
            width: titleSize.width,
            height: titleSize.height
        ))
        context.restoreGState()
    }

    private static let titleFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 13, weight: .medium)
        let descriptor = base.fontDescriptor.withSymbolicTraits(.italic)
        return NSFont(descriptor: descriptor, size: 13) ?? base
    }()
}

struct AppWindowView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: sectionBinding) {
                Text("Devices").tag(AppSection.devices)
                Text("Settings").tag(AppSection.settings)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity)
            .background(sectionBarColor)
            updateFailure
            switch model.section {
            case .devices:
                MainWindowView()
            case .settings:
                SettingsView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(model.interfaceScheme)
    }

    @ObservedObject private var updater = MacUpdater.shared

    /// Shown after an install fails. The button on the title bar stays so it can be tried again.
    @ViewBuilder
    private var updateFailure: some View {
        if updater.offer != nil, updater.activity == .idle, !updater.status.isEmpty {
            Text(updater.status)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.16))
        }
    }

    /// The bar under the title. Dark keeps the current near-black. Light uses a gray so it stays separate from the white page.
    private var sectionBarColor: Color {
        if model.interfaceScheme == .dark {
            return Color(red: 30.0 / 255, green: 30.0 / 255, blue: 30.0 / 255)
        }
        return Color(red: 228.0 / 255, green: 228.0 / 255, blue: 231.0 / 255)
    }

    private var sectionBinding: Binding<AppSection> {
        Binding(
            get: { model.section },
            set: { model.section = $0 }
        )
    }
}
