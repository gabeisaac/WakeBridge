import AppKit
import ServiceManagement

enum LoginItemController {
    static var isEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval:
            return true
        default:
            return false
        }
    }

    static var statusMessage: String? {
        switch SMAppService.mainApp.status {
        case .requiresApproval:
            return "macOS needs approval. Turn WakeBridge on in System Settings → General → Login Items."
        case .notFound:
            return "Launch at login needs WakeBridge in the Applications folder."
        case .enabled, .notRegistered:
            return nil
        @unknown default:
            return nil
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            if service.status != .enabled {
                try service.register()
            }
        } else if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
    }
}

enum AppTermination {
    /// Set only by WakeBridge's own Quit command. Dock, Vorssaint, and closing the window do not set this.
    static var requestedByUser = false

    static func quit() {
        requestedByUser = true
        NSApp.terminate(nil)
    }
}

enum DockPolicy {
    /// The Dock icon exists only while the window is open. Closing it returns to the menu bar.
    static func apply(showInDock: Bool) {
        let policy: NSApplication.ActivationPolicy = showInDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
        if showInDock {
            NSApp.unhide(nil)
        }
    }
}

extension NSApplication {
    func activateIgnoringOthers() {
        if #available(macOS 14.0, *) {
            activate()
        } else {
            activate(ignoringOtherApps: true)
        }
    }
}
