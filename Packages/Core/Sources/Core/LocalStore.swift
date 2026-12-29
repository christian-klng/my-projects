import Foundation
import GRDB

/// The projects, lists and to-dos on this Mac.
///
/// The app always reads and writes here, with or without a connection. Every change is saved in one
/// transaction together with the note that it still has to be sent to the shared database.
public final class LocalStore: Sendable {
    public enum Failure: Error, Equatable {
        /// The item does not exist or was deleted.
        case notFound
        /// The project already has `TodoList.maximumPerProject` lists.
        case tooManyLists
    }

    let database: DatabaseQueue
    private let now: @Sendable () -> Date

    /// Opens the database file and creates it if needed. Its folder has to exist.
    public convenience init(file: URL) throws {
        try self.init(database: DatabaseQueue(path: file.path(percentEncoded: false)))
    }

    init(database: DatabaseQueue, now: @escaping @Sendable () -> Date = { Date() }) throws {
        self.database = database
        self.now = now
        try Schema.migrator.migrate(database)
    }

    // MARK: Reading

    public func board() throws -> Board {
        try database.read(Self.fetchBoard)
    }

    /// The current board, followed by a new one after every change.
    public func boards() -> AsyncThrowingStream<Board, any Error> {
        observe(Self.fetchBoard)
    }

    /// Emits the current value of a query and every new value after that.
    func observe<Value: Equatable & Sendable>(
        _ fetch: @escaping @Sendable (Database) throws -> Value
    ) -> AsyncThrowingStream<Value, any Error> {
        let values = ValueObservation.tracking(fetch).removeDuplicates().values(in: database)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await value in values { continuation.yield(value) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func fetchBoard(_ db: Database) throws -> Board {
        let lists = Dictionary(grouping: try TodoList.live().fetchAll(db), by: \.projectId)
        let todos = Dictionary(grouping: try Todo.live().fetchAll(db), by: \.listId)
        // Deleting what is done must not make the plant shrink.
        let completions = Dictionary(grouping: try Row.fetchAll(db, sql: """
            SELECT lists.project_id, todos.completed_at FROM todos JOIN lists ON lists.id = todos.list_id
            WHERE todos.completed_at IS NOT NULL ORDER BY todos.completed_at
            """), by: { $0["project_id"] as UUID })
        return Board(projects: try Project.live().fetchAll(db).map { project in
            Board.ProjectContent(project: project, lists: (lists[project.id] ?? []).map { list in
                let todos = todos[list.id] ?? []
                return Board.ListContent(
                    list: list,
                    open: todos.filter { $0.completedAt == nil },
                    completed: todos.filter { $0.completedAt != nil }
                        .sorted { $0.completedAt! > $1.completedAt! }
                )
            }, completions: (completions[project.id] ?? []).map { $0["completed_at"] })
        })
    }

    // MARK: Projects

    /// Adds a project with one empty list at the end.
    @discardableResult
    public func createProject(title: String) throws -> Project {
        try write { db, date in
            let project = Project(
                id: UUID(), title: title,
                position: try self.position(in: Project.live(), after: .end, db, date), createdAt: date
            )
            try self.insert(project, db, date)
            try self.insert(
                TodoList(id: UUID(), projectId: project.id, title: "", position: 1, createdAt: date), db, date
            )
            return project
        }
    }

    public func updateProject(_ id: UUID, _ change: (inout Project) -> Void) throws {
        try write { db, date in try self.update(id, db, date, change) }
    }

    /// Moves a project behind another one, or to the front.
    public func moveProject(_ id: UUID, after previous: UUID?) throws {
        try write { db, date in
            let position = try self.position(in: Project.live(), after: .item(previous), moving: id, db, date)
            try self.update(id, db, date) { (project: inout Project) in project.position = position }
        }
    }

    /// Deletes a project together with its lists and to-dos.
    public func deleteProject(_ id: UUID) throws {
        try write { db, date in try self.delete(Project.self, id, db, date) }
    }

    // MARK: Lists

    @discardableResult
    public func createList(in projectId: UUID, title: String = "") throws -> TodoList {
        try write { db, date in
            let _: Project = try self.find(projectId, db)
            let siblings = TodoList.live(in: projectId)
            guard try siblings.fetchCount(db) < TodoList.maximumPerProject else { throw Failure.tooManyLists }
            let list = TodoList(
                id: UUID(), projectId: projectId, title: title,
                position: try self.position(in: siblings, after: .end, db, date), createdAt: date
            )
            try self.insert(list, db, date)
            return list
        }
    }

    public func updateList(_ id: UUID, _ change: (inout TodoList) -> Void) throws {
        try write { db, date in try self.update(id, db, date, change) }
    }

    /// Moves a list behind another one of the same project, or to the front.
    public func moveList(_ id: UUID, after previous: UUID?) throws {
        try write { db, date in
            let list: TodoList = try self.find(id, db)
            let siblings = TodoList.live(in: list.projectId)
            let position = try self.position(in: siblings, after: .item(previous), moving: id, db, date)
            try self.update(id, db, date) { (list: inout TodoList) in list.position = position }
        }
    }

    /// Deletes a list together with its to-dos.
    public func deleteList(_ id: UUID) throws {
        try write { db, date in try self.delete(TodoList.self, id, db, date) }
    }

    // MARK: To-dos

    /// Adds a to-do at the end of a list.
    @discardableResult
    public func createTodo(in listId: UUID, title: String) throws -> Todo {
        try write { db, date in
            let _: TodoList = try self.find(listId, db)
            let todo = Todo(
                id: UUID(), listId: listId, title: title,
                position: try self.position(in: Todo.open(in: listId), after: .end, db, date), createdAt: date
            )
            try self.insert(todo, db, date)
            return todo
        }
    }

    public func updateTodo(_ id: UUID, _ change: (inout Todo) -> Void) throws {
        try write { db, date in try self.update(id, db, date, change) }
    }

    /// Completes or reopens a to-do. Completing it twice keeps the first date.
    public func setCompleted(_ id: UUID, _ isCompleted: Bool) throws {
        try write { db, date in
            try self.update(id, db, date) { (todo: inout Todo) in
                todo.completedAt = isCompleted ? todo.completedAt ?? date : nil
            }
        }
    }

    /// Moves a to-do into a list of any project, behind an open to-do there or to the front.
    public func moveTodo(_ id: UUID, to listId: UUID, after previous: UUID?) throws {
        try write { db, date in
            let _: TodoList = try self.find(listId, db)
            let position = try self.position(
                in: Todo.open(in: listId), after: .item(previous), moving: id, db, date
            )
            try self.update(id, db, date) { (todo: inout Todo) in
                todo.listId = listId
                todo.position = position
            }
        }
    }

    public func deleteTodo(_ id: UUID) throws {
        try write { db, date in try self.delete(Todo.self, id, db, date) }
    }

    // MARK: Writing

    /// Runs one transaction. The date is rounded to the milliseconds that the database stores.
    private func write<Result>(_ body: (Database, Date) throws -> Result) throws -> Result {
        let milliseconds = (now().timeIntervalSince1970 * 1000).rounded()
        return try database.write { try body($0, Date(timeIntervalSince1970: milliseconds / 1000)) }
    }

    private func find<Record: SyncedRecord>(_ id: UUID, _ db: Database) throws -> Record {
        guard let record = try Record.live().filter(Column("id") == id.databaseText).fetchOne(db) else {
            throw Failure.notFound
        }
        return record
    }

    private func insert(_ record: some SyncedRecord, _ db: Database, _ date: Date) throws {
        try record.insert(db)
        let columns = try record.databaseDictionary.filter { $0.key != "id" && !$0.value.isNull }.keys
        try markChanged(record, columns, db, date)
    }

    private func update<Record: SyncedRecord>(
        _ id: UUID, _ db: Database, _ date: Date, _ change: (inout Record) -> Void
    ) throws {
        var record: Record = try find(id, db)
        let old = try record.databaseDictionary
        change(&record)
        let changed = try record.databaseDictionary.filter { $0.value != old[$0.key] }.keys
        guard !changed.isEmpty else { return }
        try record.update(db, columns: changed.map { Column($0) })
        try markChanged(record, changed, db, date)
    }

    /// Only marks the row, so that other Macs learn about it. What belongs to the row stays as it is
    /// and disappears from the board with it.
    private func delete<Record: SyncedRecord>(
        _: Record.Type, _ id: UUID, _ db: Database, _ date: Date
    ) throws {
        try update(id, db, date) { (record: inout Record) in record.deletedAt = date }
    }

    private func markChanged(
        _ record: some SyncedRecord, _ columns: some Sequence<String>, _ db: Database, _ date: Date
    ) throws {
        // The latest change to a field wins, so timestamps always grow, even if the clock is set back.
        let last: Int64 = try SyncState.get(.lastTimestamp, db) ?? 0
        let changedAt = max(Int64((date.timeIntervalSince1970 * 1000).rounded()), last + 1)
        try SyncState.set(.lastTimestamp, changedAt, db)
        let version = FieldVersion(at: changedAt, by: try SyncState.get(.deviceId, db) ?? "")
        for column in columns {
            try version.save(
                table: type(of: record).databaseTableName, row: record.id.databaseText, column: column,
                isPending: true, db
            )
        }
    }

    // MARK: Sorting

    private enum Destination {
        case end
        /// Behind this item, or at the front for `nil`.
        case item(UUID?)
    }

    /// The position for an item among its siblings. Renumbers them if there is no room left.
    private func position<Record: SyncedRecord>(
        in request: QueryInterfaceRequest<Record>, after destination: Destination, moving id: UUID? = nil,
        _ db: Database, _ date: Date
    ) throws -> Double {
        let siblings = try request.fetchAll(db).filter { $0.id != id }
        let index: Int
        switch destination {
        case .end: index = siblings.count
        case .item(nil): index = 0
        case .item(let previous?):
            guard let found = siblings.firstIndex(where: { $0.id == previous }) else { throw Failure.notFound }
            index = found + 1
        }
        let previous = index > 0 ? siblings[index - 1].position : nil
        let next = index < siblings.count ? siblings[index].position : nil
        if let position = Ordering.position(after: previous, before: next) { return position }

        for (offset, sibling) in siblings.enumerated() {
            try update(sibling.id, db, date) { (record: inout Record) in
                record.position = Double(offset < index ? offset + 1 : offset + 2)
            }
        }
        return Double(index + 1)
    }
}
