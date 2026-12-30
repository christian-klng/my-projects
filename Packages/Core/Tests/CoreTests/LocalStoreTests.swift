import Foundation
import GRDB
import Testing
@testable import Core

struct LocalStoreTests {
    let store: LocalStore
    let clock = TestClock()

    init() throws {
        store = try LocalStore(database: DatabaseQueue(), now: { [clock] in clock.now })
    }

    // MARK: Restart

    /// Each case is one kind of change the user can make.
    @Test(arguments: Change.allCases)
    func changeSurvivesRestart(_ change: Change) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "store.sqlite")

        let first = try LocalStore(file: file)
        let project = try first.createProject(title: "A")
        try first.createProject(title: "B")
        let list = try #require(first.board().projects.first?.lists.first).list
        let second = try first.createList(in: project.id, title: "Later")
        let todo = try first.createTodo(in: list.id, title: "One")
        try first.createTodo(in: list.id, title: "Two")
        let before = try first.board()
        try first.markAllSent()

        try change.apply(to: first, project: project.id, list: list.id, otherList: second.id, todo: todo.id)
        let board = try first.board()
        let queue = try first.pendingFields()
        #expect(board != before)
        #expect(!queue.isEmpty)
        try first.database.close()

        let reopened = try LocalStore(file: file)
        #expect(try reopened.board() == board)
        #expect(try reopened.pendingFields() == queue)
    }

    enum Change: CaseIterable {
        case createProject, updateProject, moveProject, deleteProject
        case createList, updateList, moveList, deleteList
        case createTodo, updateTodo, completeTodo, moveTodo, deleteTodo

        func apply(to store: LocalStore, project: UUID, list: UUID, otherList: UUID, todo: UUID) throws {
            switch self {
            case .createProject: try store.createProject(title: "New")
            case .updateProject:
                try store.updateProject(project) {
                    $0.title = "Changed"
                    $0.color = .pink
                    $0.symbol = "star"
                    $0.logo = Data([1, 2, 3])
                    $0.githubRepo = "owner/name"
                }
            case .moveProject:
                let last = try #require(store.board().projects.last)
                try store.moveProject(project, after: last.id)
            case .deleteProject: try store.deleteProject(project)
            case .createList: try store.createList(in: project, title: "New")
            case .updateList: try store.updateList(list) { $0.title = "Changed" }
            case .moveList: try store.moveList(list, after: otherList)
            case .deleteList: try store.deleteList(list)
            case .createTodo: try store.createTodo(in: list, title: "New")
            case .updateTodo:
                try store.updateTodo(todo) {
                    $0.title = "Changed"
                    $0.emoji = "🌱"
                    $0.isUrgent = true
                }
            case .completeTodo: try store.setCompleted(todo, true)
            case .moveTodo: try store.moveTodo(todo, to: otherList, after: nil)
            case .deleteTodo: try store.deleteTodo(todo)
            }
        }
    }

    // MARK: Queue

    @Test func onlyChangedFieldsArePending() throws {
        let (_, _, todo) = try makeTodo()
        try store.markAllSent()
        try store.updateTodo(todo.id) { $0.title = "Changed" }
        try store.updateTodo(todo.id) { $0.title = "Changed" }
        #expect(try store.pendingFields().map(\.column) == ["title"])
        #expect(try store.pendingFields().map(\.row) == [todo.id.uuidString.lowercased()])
    }

    @Test func clearedFieldIsPending() throws {
        let (_, _, todo) = try makeTodo()
        try store.setCompleted(todo.id, true)
        try store.markAllSent()
        try store.setCompleted(todo.id, false)
        #expect(try store.pendingFields().map(\.column) == ["completed_at"])
    }

    /// The user can edit a field again while its previous change is being sent.
    @Test func editDuringSyncStaysPending() throws {
        let (_, _, todo) = try makeTodo()
        let sent = try store.outgoing(to: "database", at: 0)
        try store.updateTodo(todo.id) { $0.title = "Newer" }
        try store.apply(Incoming(revision: 0), confirming: sent)
        #expect(try store.pendingFields().map(\.column) == ["title"])
    }

    @Test func timestampsGrowWhenTheClockIsSetBack() throws {
        let (_, _, todo) = try makeTodo()
        let last = try #require(store.pendingFields().map(\.at).max())
        clock.advance(by: -3600)
        try store.updateTodo(todo.id) { $0.title = "Later" }
        #expect(try #require(store.pendingFields().map(\.at).max()) > last)
    }

    /// Without this, a change could be visible here but never reach the shared database.
    @Test func changeIsRolledBackWhenItCannotBeMarkedAsPending() throws {
        let (_, _, todo) = try makeTodo()
        try store.database.write { db in
            try db.execute(sql: """
                CREATE TRIGGER fail BEFORE INSERT ON field_versions BEGIN SELECT RAISE(ABORT, 'full'); END
                """)
        }
        let before = try store.board()
        #expect(throws: DatabaseError.self) { try store.updateTodo(todo.id) { $0.title = "Lost" } }
        #expect(try store.board() == before)
    }

    // MARK: Lists and to-dos

    @Test func fifthListIsRejected() throws {
        let project = try store.createProject(title: "A")
        for _ in 1..<TodoList.maximumPerProject { try store.createList(in: project.id) }
        #expect(throws: LocalStore.Failure.tooManyLists) { try store.createList(in: project.id) }

        let first = try #require(store.board().projects.first?.lists.first)
        try store.deleteList(first.id)
        try store.createList(in: project.id)
        #expect(try store.board().projects.first?.lists.count == 4)
    }

    @Test func deletedItemsCannotBeChanged() throws {
        let (project, list, todo) = try makeTodo()
        try store.deleteTodo(todo.id)
        #expect(throws: LocalStore.Failure.notFound) { try store.setCompleted(todo.id, true) }
        try store.deleteList(list.id)
        #expect(throws: LocalStore.Failure.notFound) { try store.createTodo(in: list.id, title: "X") }
        try store.deleteProject(project.id)
        #expect(throws: LocalStore.Failure.notFound) { try store.createList(in: project.id) }
        #expect(try store.board().projects.isEmpty)
    }

    @Test func completedTodosStayInPlaceUntilTheWeekIsOver() throws {
        let (_, list, first) = try makeTodo()
        let second = try store.createTodo(in: list.id, title: "Second")
        try store.setCompleted(first.id, true)
        let completedAt = try content(of: list).todos.first?.completedAt
        clock.advance(by: 60)
        try store.setCompleted(first.id, true)
        #expect(try content(of: list).todos.first?.completedAt == completedAt)

        var shown = try content(of: list)
        #expect(shown.current(now: clock.now).map(\.id) == [first.id, second.id])
        #expect(shown.archived(now: clock.now).isEmpty)
        #expect(shown.open.map(\.id) == [second.id])

        let nextWeek = clock.now.addingTimeInterval(7 * 86400)
        #expect(shown.current(now: nextWeek).map(\.id) == [second.id])
        #expect(shown.archived(now: nextWeek).map(\.id) == [first.id])

        try store.setCompleted(first.id, false)
        shown = try content(of: list)
        #expect(shown.current(now: nextWeek).map(\.id) == [first.id, second.id])
    }

    @Test func archiveStartsOnMonday() throws {
        let list = TodoList(id: UUID(), projectId: UUID(), title: "", position: 1, createdAt: .distantPast)
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        func date(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }
        // Monday starts at 23:00 UTC in Berlin.
        let todos = try ["2026-12-19T12:00:00Z", "2026-12-20T22:59:59Z", "2026-12-20T23:00:00Z"].map {
            Todo(id: UUID(), listId: list.id, title: $0, position: 1, completedAt: try date($0), createdAt: .distantPast)
        }
        let content = Board.ListContent(list: list, todos: todos)
        let sunday = try date("2026-12-27T22:00:00Z")
        #expect(content.current(now: sunday, timeZone: berlin) == [todos[2]])
        #expect(content.archived(now: sunday, timeZone: berlin) == [todos[1], todos[0]])
        #expect(content.current(now: try date("2026-12-27T23:00:00Z"), timeZone: berlin).isEmpty)
    }

    @Test func todosMoveBesideCompletedOnes() throws {
        let (_, list, first) = try makeTodo()
        let ids = try ["b", "c"].map { try store.createTodo(in: list.id, title: $0).id }
        try store.setCompleted(ids[0], true)
        try store.moveTodo(first.id, to: list.id, after: ids[0])
        #expect(try content(of: list).todos.map(\.id) == [ids[0], first.id, ids[1]])
        let new = try store.createTodo(in: list.id, title: "d")
        #expect(try content(of: list).todos.last?.id == new.id)
    }

    @Test func deletedTodosStillCountForThePlant() throws {
        let (_, list, first) = try makeTodo()
        let second = try store.createTodo(in: list.id, title: "Second")
        for id in [first.id, second.id] { try store.setCompleted(id, true) }
        try store.deleteTodo(first.id)
        try store.deleteList(list.id)
        #expect(try store.board().projects.first?.completions == [clock.now, clock.now])
    }

    // MARK: Sorting

    @Test func todosMoveWithinAndBetweenLists() throws {
        let project = try store.createProject(title: "A")
        let list = try #require(store.board().projects.first?.lists.first).list
        let other = try store.createList(in: project.id)
        let ids = try ["a", "b", "c"].map { try store.createTodo(in: list.id, title: $0).id }

        try store.moveTodo(ids[2], to: list.id, after: nil)
        #expect(try content(of: list).open.map(\.title) == ["c", "a", "b"])
        try store.moveTodo(ids[2], to: list.id, after: ids[0])
        #expect(try content(of: list).open.map(\.title) == ["a", "c", "b"])
        try store.moveTodo(ids[0], to: other.id, after: nil)
        #expect(try content(of: list).open.map(\.title) == ["c", "b"])
        #expect(try content(of: other).open.map(\.title) == ["a"])
    }

    /// Halving the same gap runs out of numbers after about 50 moves.
    @Test func orderStaysCorrectAfterManyMovesIntoTheSameGap() throws {
        let (_, list, first) = try makeTodo()
        var expected = [first.id]
        for index in 0..<120 {
            let todo = try store.createTodo(in: list.id, title: "\(index)")
            try store.moveTodo(todo.id, to: list.id, after: first.id)
            expected.insert(todo.id, at: 1)
        }
        #expect(try content(of: list).open.map(\.id) == expected)
    }

    // MARK: Observation

    @Test(.timeLimit(.minutes(1))) func observersReceiveChanges() async throws {
        var boards = store.boards().makeAsyncIterator()
        #expect(try await boards.next()?.projects.isEmpty == true)
        try store.createProject(title: "A")
        #expect(try await boards.next()?.projects.map(\.project.title) == ["A"])
    }

    @Test func unknownColorBecomesGray() throws {
        let project = try store.createProject(title: "A")
        try store.database.write { try $0.execute(sql: "UPDATE projects SET color = 'ultraviolet'") }
        #expect(try store.board().projects.first?.project.color == .gray)

        try store.markAllSent()
        try store.updateProject(project.id) { $0.title = "B" }
        #expect(try store.pendingFields().map(\.column) == ["title"])
    }

    // MARK: Helpers

    private func makeTodo() throws -> (Project, TodoList, Todo) {
        let project = try store.createProject(title: "Project")
        let list = try #require(store.board().projects.first?.lists.first).list
        return (project, list, try store.createTodo(in: list.id, title: "First"))
    }

    private func content(of list: TodoList) throws -> Board.ListContent {
        try #require(store.board().projects.flatMap(\.lists).first { $0.id == list.id })
    }
}

struct PendingField: Equatable {
    let row: String, column: String, at: Int64
}

extension LocalStore {
    func pendingFields() throws -> [PendingField] {
        try database.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM field_versions WHERE is_pending = 1 ORDER BY 1, 2, 3")
                .map { PendingField(row: $0["row_id"], column: $0["column_name"], at: $0["changed_at"]) }
        }
    }

    func markAllSent() throws {
        try apply(Incoming(revision: 0), confirming: outgoing(to: "database", at: 0))
    }
}

/// A clock that only moves when a test says so.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_800_000_000)

    var now: Date { lock.withLock { date } }

    func advance(by seconds: TimeInterval) { lock.withLock { date += seconds } }
}
