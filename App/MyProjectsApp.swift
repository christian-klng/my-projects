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
                        .task(id: GitHubUpdate(repositories: model.repositories, token: model.github.tokenVersion)) {
                            await model.github.keepUpdated(model.repositories)
                        }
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
            SettingsView(model: try? launch.get())
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}

/// The updates start again when one of these changes.
private struct GitHubUpdate: Equatable {
    let repositories: Set<String>
    let token: Int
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
