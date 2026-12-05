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
        window.minSize = NSSize(width: 480, height: 520)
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

    /// Paints only the system title bar. The section bar stays in the content below it.
    private func installTitlebar(on window: NSWindow) {
        guard let container = titlebarContainer(for: window) else { return }
        if !container.subviews.contains(where: { $0 is TitlebarChrome }) {
            let chrome = TitlebarChrome(frame: container.bounds)
            chrome.autoresizingMask = [.width, .height]
            container.addSubview(chrome, positioned: .below, relativeTo: container.subviews.first)
        }
        installUpdateButton(in: container)
        installTitleButton(in: container)
    }

    /// The title sits over the gradient, in the same place the drawn title used to be, and opens the guide.
    private func installTitleButton(in container: NSView) {
        let host: ClearHostingView<WakeBridgeTitleButton>
        if let existing = container.subviews.compactMap({ $0 as? ClearHostingView<WakeBridgeTitleButton> }).first {
            host = existing
        } else {
            host = ClearHostingView(rootView: WakeBridgeTitleButton())
            host.translatesAutoresizingMaskIntoConstraints = true
            host.autoresizingMask = [.maxXMargin, .minYMargin, .maxYMargin]
            container.addSubview(host)
        }
        host.layoutSubtreeIfNeeded()
        let fitted = host.fittingSize
        let width = min(max(fitted.width, 120), max(container.bounds.width * 0.55, 120))
        let height = min(max(fitted.height, 22), max(container.bounds.height - 4, 22))
        host.setFrameSize(NSSize(width: width, height: height))
        host.setFrameOrigin(NSPoint(
            x: 78,
            y: (container.bounds.height - height) / 2
        ))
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

/// The window's title bar gradient. The title is a button laid on top of it.
private final class TitlebarChrome: NSView {
    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.clip(to: bounds)

        let purple = CGColor(srgbRed: 0x85 / 255, green: 0x59 / 255, blue: 0xA5 / 255, alpha: 1)
        let teal = CGColor(srgbRed: 0x59 / 255, green: 0xA5 / 255, blue: 0x9A / 255, alpha: 1)
        let locations: [CGFloat] = [0.10, 0.90]
        if let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [purple, teal] as CFArray,
            locations: locations
        ) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: bounds.midY),
                end: CGPoint(x: bounds.maxX, y: bounds.midY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        context.restoreGState()
    }
}

/// The window title. Tapping it opens the guide.
private struct WakeBridgeTitleButton: View {
    var body: some View {
        Button {
            GuideRequest.shared.isPresented = true
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "bolt.horizontal.circle")
                    .font(.system(size: 16, weight: .medium))
                Text("WakeBridge")
                    .font(.system(size: 16, weight: .semibold).italic())
            }
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .help("About WakeBridge")
        .accessibilityLabel("WakeBridge")
        .accessibilityHint("About and how to use WakeBridge")
    }
}

@MainActor
final class GuideRequest: ObservableObject {
    static let shared = GuideRequest()
    @Published var isPresented = false
}

struct AppWindowView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var guide = GuideRequest.shared
    @State private var showAdd = false
    @State private var showBridgeList = false

    var body: some View {
        VStack(spacing: 0) {
            controlBar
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
        .sheet(isPresented: $guide.isPresented) {
            AboutGuide()
        }
        .sheet(isPresented: bridgeEditorPresented) {
            if let id = model.bridgeToEdit, let bridge = model.bridges.first(where: { $0.id == id }) {
                BridgeEditorView(bridge: bridge)
                    .environmentObject(model)
            }
        }
        .sheet(isPresented: $showAdd) {
            DeviceEditorView(device: nil, title: "Add Device") { device in
                model.addDevice(device)
                showAdd = false
            } onCancel: {
                showAdd = false
            }
        }
    }

    /// Devices and Settings share the row with Refresh and Add. A narrow window keeps the words as icons so the address can shrink instead of the window refusing to.
    private var controlBar: some View {
        GeometryReader { proxy in
            controlRow(compact: proxy.size.width < 600)
                .padding(.horizontal, 16)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(height: 44)
        .background(sectionBarColor)
        .accessibilityElement(children: .contain)
    }

    private var bridgeEditorPresented: Binding<Bool> {
        Binding(
            get: { model.bridgeToEdit != nil },
            set: { if !$0 { model.bridgeToEdit = nil } }
        )
    }

    @ViewBuilder
    private var bridgeSummary: some View {
        if BridgeList.showsChooser(model.bridges) {
            Button {
                showBridgeList = true
            } label: {
                HStack(spacing: 4) {
                    Text("\(model.bridges.count) bridges")
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
            }
            .buttonStyle(.plain)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: true, vertical: false)
            .popover(isPresented: $showBridgeList, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(model.bridges) { bridge in
                        Button {
                            showBridgeList = false
                            model.section = .settings
                            model.bridgeToEdit = bridge.id
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bridge.title)
                                    .lineLimit(1)
                                Text("\(bridge.address) · \(model.bridgeStatus(bridge))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
                .frame(width: 280)
            }
        } else {
            Text(model.bridgeAddress)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(-1)
        }
    }

    private func controlRow(compact: Bool) -> some View {
        HStack(spacing: 10) {
            Picker("Section", selection: sectionBinding) {
                Text("Devices").tag(AppSection.devices)
                Text("Settings").tag(AppSection.settings)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize(horizontal: true, vertical: false)
            bridgeSummary
            Spacer(minLength: 8)
            if model.section == .devices {
                if compact {
                    compactActions
                } else {
                    labeledActions
                }
            }
        }
    }

    private var labeledActions: some View {
        HStack(spacing: 8) {
            Button("Refresh", action: refresh)
                .help("Checks which computers are on. Does not wake them.")
                .disabled(model.devices.isEmpty)
            Button("Add Device", action: addDevice)
                .help("Add a computer for the bridge to wake.")
                .keyboardShortcut("n", modifiers: .command)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var compactActions: some View {
        HStack(spacing: 8) {
            Button(action: refresh) {
                Image(systemName: "arrow.clockwise")
            }
            .help("Checks which computers are on. Does not wake them.")
            .accessibilityLabel("Refresh")
            .disabled(model.devices.isEmpty)
            Button(action: addDevice) {
                Image(systemName: "plus")
            }
            .help("Add a computer for the bridge to wake.")
            .accessibilityLabel("Add Device")
            .keyboardShortcut("n", modifiers: .command)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func refresh() {
        model.refreshAllQuietly()
    }

    private func addDevice() {
        showAdd = true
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
