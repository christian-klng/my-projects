import Core
import SwiftUI

@main
struct MyProjectsApp: App {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @State private var launch = Result { try AppModel.open() }

    var body: some Scene {
        Window("My Projects", id: "main") {
            Group {
                switch launch {
                case .success(let model):
                    MainView()
                        .environment(model)
                        .task { await model.observeBoard() }
                        .task { await model.observeDays() }
                        .task { await model.sync.run() }
                        .failureAlert(model)
                case .failure(let error):
                    // Without its data the app cannot do anything useful.
                    ContentUnavailableView(
                        "Cannot open your projects", systemImage: "externaldrive.badge.exclamationmark",
                        description: Text(error.localizedDescription)
                    )
                }
            }
            .preferredColorScheme(appearance.colorScheme)
        }
        .defaultSize(width: 1100, height: 720)

        Settings {
            SettingsView(sync: try? launch.get().sync)
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}

private extension View {
    func failureAlert(_ model: AppModel) -> some View {
        alert(
            "Something went wrong",
            isPresented: Binding { model.failure != nil } set: { if !$0 { model.failure = nil } },
            presenting: model.failure
        ) { _ in } message: { Text($0) }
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
