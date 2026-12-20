import AppKit
import Carbon
import Combine
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    static let shared = StatusItemController()

    private var statusItem: NSStatusItem?
    private var panel: NSPanel?
    private var outsideClick: Any?
    private var insideClick: Any?
    private var modelSink: AnyCancellable?
    private var hotKey: EventHotKeyRef?
    private var model: AppModel?
    private var spinTimer: Timer?
    private var spinAngle: CGFloat = 0

    func install(model: AppModel) {
        guard statusItem == nil else { return }
        self.model = model
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.imageScaling = .scaleProportionallyDown
        item.button?.target = self
        item.button?.action = #selector(click(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        refreshIcon()
        DispatchQueue.main.async { [weak self] in self?.refreshIcon() }
        modelSink = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refreshIcon() }
        }
        applyHotKey()
        watchForUpdates()
    }

    private var updaterSink: AnyCancellable?

    private func watchForUpdates() {
        guard updaterSink == nil else { return }
        updaterSink = MacUpdater.shared.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.resizeMenuIfNeeded() }
        }
    }

    /// Keeps the top of the menu under the status item when the Update button appears.
    private func resizeMenuIfNeeded() {
        guard let panel, let host = panel.contentView else { return }
        host.layoutSubtreeIfNeeded()
        let height = max(host.fittingSize.height, 80)
        guard abs(panel.frame.height - height) > 1 else { return }
        var frame = panel.frame
        let top = frame.maxY
        frame.size.height = height
        frame.origin.y = top - height
        panel.setFrame(frame, display: true)
    }

    @objc private func click(_ sender: NSStatusBarButton) {
        guard let model else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            hideMenu()
            model.wakeFromRightClick()
            return
        }
        toggleMenu()
    }

    private func toggleMenu() {
        if panel?.isVisible == true {
            hideMenu()
        } else {
            showMenu()
        }
    }

    private func showMenu() {
        guard let model, let button = statusItem?.button else { return }
        let host = NSHostingView(
            rootView: MenuBarContentView()
                .environmentObject(model)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        )
        let size = host.fittingSize
        host.frame.size = NSSize(width: 320, height: max(size.height, 80))
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: host.frame.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = host
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let window = button.window {
            let rect = window.convertToScreen(button.bounds)
            let origin = NSPoint(x: rect.midX - host.frame.width / 2, y: rect.minY - host.frame.height - 4)
            panel.setFrameOrigin(origin)
        }
        panel.appearance = model.settings.appearance.nsAppearance
        panel.orderFrontRegardless()
        self.panel = panel
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.hideMenu() }
        }
        insideClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.hideMenuIfClickIsOutsideMenu(event)
            }
            return event
        }
    }

    /// Closes the menu. Opening the window calls this so the menu does not stay on top of it.
    func hideMenu() {
        panel?.orderOut(nil)
        panel = nil
        if let outsideClick {
            NSEvent.removeMonitor(outsideClick)
            self.outsideClick = nil
        }
        if let insideClick {
            NSEvent.removeMonitor(insideClick)
            self.insideClick = nil
        }
    }

    private func hideMenuIfClickIsOutsideMenu(_ event: NSEvent) {
        guard panel != nil else { return }
        if event.window === panel { return }
        if event.window === statusItem?.button?.window { return }
        hideMenu()
    }

    private func refreshIcon() {
        guard let model, let button = statusItem?.button else { return }
        button.imageScaling = .scaleProportionallyDown
        button.toolTip = model.statusToolTip
        let side = iconSide(button)
        if model.isWaking {
            stopSpinning()
            button.image = MenuBarIcon.image(for: .working, side: side)
        } else if model.isRefreshing {
            startSpinning(side: side)
        } else {
            stopSpinning()
            button.image = MenuBarIcon.image(for: model.menuBarStatus, side: side)
        }
    }

    private func iconSide(_ button: NSStatusBarButton) -> CGFloat {
        let height = button.bounds.height
        return height > 1 ? height : NSStatusBar.system.thickness
    }

    private func startSpinning(side: CGFloat) {
        guard spinTimer == nil else { return }
        spinAngle = 0
        statusItem?.button?.image = MenuBarIcon.image(for: .working, angle: 0, side: side)
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.model?.isRefreshing == true, self.model?.isWaking != true, let button = self.statusItem?.button else { return }
                self.spinAngle = (self.spinAngle + 30).truncatingRemainder(dividingBy: 360)
                button.image = MenuBarIcon.image(for: .working, angle: self.spinAngle, side: self.iconSide(button))
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        spinTimer = timer
    }

    private func stopSpinning() {
        spinTimer?.invalidate()
        spinTimer = nil
        spinAngle = 0
    }

    func apply(_ appearance: NSAppearance?) {
        panel?.appearance = appearance
    }

    func applyHotKey() {
        installHotKeyHandlerIfNeeded()
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        guard let model, model.settings.hotKeyEnabled else { return }
        let hotKeyID = EventHotKeyID(signature: OSType(0x574B4252), id: 1)
        RegisterEventHotKey(
            UInt32(model.settings.hotKeyCode),
            UInt32(model.settings.hotKeyModifiers),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
    }

    private var hotKeyHandlerInstalled = false

    private func installHotKeyHandlerIfNeeded() {
        guard !hotKeyHandlerInstalled else { return }
        hotKeyHandlerInstalled = true
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
            Task { @MainActor in
                AppRuntime.model.wakeFavorite()
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
