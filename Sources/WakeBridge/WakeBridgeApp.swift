import AppKit
import Carbon
import SwiftUI
import WakeBridgeCore

@MainActor
enum AppRuntime {
    static let model: AppModel = {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("WakeBridge-xctest-\(UUID().uuidString)", isDirectory: true)
            return AppModel(store: Store(directory: directory))
        }
        return AppModel()
    }()
}

@main
struct WakeBridgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppRuntime.model

    var body: some Scene {
        MenuBarExtra(isInserted: .constant(false)) {
            EmptyView()
        } label: {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    WindowPresenter.shared.show(.settings, model: model)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(replacing: .appTermination) {
                Button("Quit WakeBridge") {
                    AppTermination.quit()
                }
                .keyboardShortcut("q")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appearanceObserver: NSObjectProtocol?
    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            DockPolicy.apply(showInDock: false)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            self,
            selector: #selector(willSleep(_:)),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(didWake(_:)),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        appearanceObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                guard AppRuntime.model.settings.appearance == .system else { return }
                AppearanceController.apply(.system)
            }
        }
        Task { @MainActor in
            AppearanceController.apply(AppRuntime.model.settings.appearance)
            StatusItemController.shared.install(model: AppRuntime.model)
            WakeNotifier.prepare()
            registerWakeLink()
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
                MacUpdater.shared.startAutomaticChecks()
            }
            AppRuntime.model.refreshLoginItemStatus()
            if ProcessInfo.processInfo.arguments.contains("--show-settings") {
                WindowPresenter.shared.show(.settings, model: AppRuntime.model)
            } else if ProcessInfo.processInfo.arguments.contains("--show-window") {
                WindowPresenter.shared.show(.devices, model: AppRuntime.model)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppTermination.requestedByUser else {
            MainActor.assumeIsolated {
                WindowPresenter.shared.dismissToMenuBar()
            }
            return .terminateCancel
        }
        return .terminateNow
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            Task { @MainActor in
                AppRuntime.model.open(url: url)
            }
        }
    }

    @objc func handleGetURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: AEKeyword(0x2D2D2D2D))?.stringValue,
              let url = URL(string: string) else { return }
        Task { @MainActor in
            AppRuntime.model.open(url: url)
        }
    }

    private func registerWakeLink() {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            Task { @MainActor in
                WindowPresenter.shared.show(.devices, model: AppRuntime.model)
            }
        }
        return true
    }

    @objc private func willSleep(_ notification: Notification) {
        Task { @MainActor in
            AppRuntime.model.macWillSleep()
        }
    }

    @objc private func didWake(_ notification: Notification) {
        Task { @MainActor in
            AppRuntime.model.macDidWake()
            await MacUpdater.shared.checkIfDue()
        }
    }
}
