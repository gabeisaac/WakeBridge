import SwiftUI

extension AppAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// Light and Dark are fixed. System uses the iPhone's current appearance.
    var resolvedColorScheme: ColorScheme {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system:
            return UIScreen.main.traitCollection.userInterfaceStyle == .dark ? .dark : .light
        }
    }
}

@main
struct PhoneApp: App {
    @StateObject private var model = PhoneModel()

    init() {
        PhoneNotifier.prepare()
    }

    var body: some Scene {
        WindowGroup {
            PhoneRootView()
                .environmentObject(model)
                .preferredColorScheme(model.interfaceScheme)
        }
    }
}
