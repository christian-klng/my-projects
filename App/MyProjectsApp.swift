import Core
import SwiftUI

@main
struct MyProjectsApp: App {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some Scene {
        Window("My Projects", id: "main") {
            MainView()
                .preferredColorScheme(appearance.colorScheme)
        }
        .defaultSize(width: 1100, height: 720)

        Settings {
            SettingsView()
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}

extension Appearance {
    /// `nil` follows the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
