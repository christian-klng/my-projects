import Core
import SwiftUI

/// The state of the app. Views read the board from here and change it through `perform`.
@Observable
final class AppModel {
    let store: LocalStore
    let sync: SyncController
    let github: GitHubController
    private(set) var board = Board()
    /// Changes at least once a day, because the plants depend on the week.
    private(set) var now = Date.now
    /// Shown as an alert.
    var failure: String?
    /// A project that was just created, so its title starts in editing mode.
    var newProjectId: UUID?

    /// A project that fills the window.
    var openedProjectId: UUID?

    /// The only project on screen. `nil` when several are visible.
    var projectInView: Board.ProjectContent? {
        board.projects.first { $0.id == openedProjectId } ?? (board.projects.count == 1 ? board.projects.first : nil)
    }

    var dragged: DragItem?
    var dropTarget: DropTarget?

    /// The GitHub repositories of all projects.
    var repositories: Set<String> { Set(board.projects.compactMap(\.project.githubRepo)) }

    init(store: LocalStore, github: GitHubController) {
        self.store = store
        self.github = github
        sync = SyncController(store: store)
    }

    /// Opens the store in the user's Application Support folder. Debug builds never touch the real data
    /// and can use any folder with the launch argument `-storeFolder <path>`.
    static func open() throws -> AppModel {
        var folder = URL.applicationSupportDirectory.appending(path: "My Projects")
        #if DEBUG
        folder = URL.applicationSupportDirectory.appending(path: "My Projects Debug")
        if let path = UserDefaults.standard.string(forKey: "storeFolder") { folder = URL(filePath: path) }
        #endif
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return AppModel(
            store: try LocalStore(file: folder.appending(path: "store.sqlite")),
            github: GitHubController(cacheFile: folder.appending(path: "github.json"))
        )
    }

    func observeBoard() async {
        do {
            for try await board in store.boards() {
                now = .now
                withAnimation(.snappy) { self.board = board }
            }
        } catch {
            failure = error.localizedDescription
        }
    }

    func observeDays() async {
        for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) { now = .now }
    }

    @discardableResult
    func perform<Result>(_ change: (LocalStore) throws -> Result) -> Result? {
        do {
            return try change(store)
        } catch LocalStore.Failure.notFound {
            // Another Mac deleted the item a moment ago. The board already shows that.
            return nil
        } catch {
            failure = error.localizedDescription
            return nil
        }
    }

    func createList(in projectId: UUID) {
        perform { try $0.createList(in: projectId) }
    }

    func createProject() {
        newProjectId = perform { try $0.createProject(title: "") }?.id
    }
}
