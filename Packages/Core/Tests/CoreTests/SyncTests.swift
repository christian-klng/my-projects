import Foundation
import GRDB
import Logging
import PostgresNIO
import Testing
@testable import Core

/// Runs against a real PostgreSQL server, for example the one in `docker-compose.yml`. Every test
/// creates its own database there.
@Suite(.enabled(if: TestServer.url != nil, "Set TEST_DATABASE_URL to run these tests."), .timeLimit(.minutes(1)))
struct SyncTests {
    @Test func twoMacsReachTheSameState() async throws {
        try await withTwoMacs { a, b, _ in
            let project = try a.store.createProject(title: "Website")
            try a.store.updateProject(project.id) {
                $0.color = .pink
                $0.logo = Data([0, 127, 255])
                $0.githubRepo = "owner/name"
            }
            let list = try #require(a.store.board().projects.first?.lists.first).list
            let todo = try a.store.createTodo(in: list.id, title: #"Quote " and \ and 🌱"#)
            try a.store.updateTodo(todo.id) {
                $0.emoji = "👩‍💻"
                $0.isUrgent = true
            }
            let done = try a.store.createTodo(in: list.id, title: "Done")
            try a.store.setCompleted(done.id, true)
            try b.store.createProject(title: "From B")

            try await a.sync()
            try await b.sync()
            try await a.sync()

            #expect(try a.store.board() == b.store.board())
            #expect(try a.store.board().projects.count == 2)
            let copy = try #require(b.store.board().projects.first { $0.id == project.id })
            #expect(copy.project.logo == Data([0, 127, 255]))
            #expect(copy.lists.first?.open.first?.title == #"Quote " and \ and 🌱"#)
            #expect(copy.lists.first?.todos.count { $0.completedAt != nil } == 1)
            #expect(try !a.store.hasPendingChanges())
            #expect(try !b.store.hasPendingChanges())
        }
    }

    @Test func offlineEditsOfDifferentFieldsAreMerged() async throws {
        try await withSharedTodo { a, b, todo in
            try a.store.updateTodo(todo) { $0.title = "Title from A" }
            try b.store.updateTodo(todo) { $0.isUrgent = true }
            try await syncAll(a, b)
            let merged = try #require(a.store.board().projects.first?.lists.first?.open.first)
            #expect(merged.title == "Title from A")
            #expect(merged.isUrgent)
        }
    }

    /// The order of the syncs must not matter, only the time of the edits.
    @Test(arguments: [true, false])
    func laterEditOfTheSameFieldWins(laterMacSyncsFirst: Bool) async throws {
        try await withSharedTodo { a, b, todo in
            try a.store.updateTodo(todo) { $0.title = "Earlier" }
            try await Task.sleep(for: .milliseconds(5))
            try b.store.updateTodo(todo) { $0.title = "Later" }
            if laterMacSyncsFirst { try await b.sync() }
            try await syncAll(a, b)
            #expect(try a.store.board().projects.first?.lists.first?.open.first?.title == "Later")
        }
    }

    @Test func deletionWinsOverALaterEdit() async throws {
        try await withSharedTodo { a, b, todo in
            try a.store.deleteTodo(todo)
            try await Task.sleep(for: .milliseconds(5))
            try b.store.updateTodo(todo) { $0.title = "Edited" }
            try await syncAll(a, b)
            #expect(try a.store.board().projects.first?.lists.first?.open.isEmpty == true)
        }
    }

    @Test func editAfterSeeingAChangeWinsDespiteASlowClock() async throws {
        try await withSharedTodo { a, b, todo in
            try a.store.updateTodo(todo) { $0.title = "From A" }
            try await syncAll(a, b)
            let slow = Mac(try LocalStore(database: b.store.database, now: { Date(timeIntervalSince1970: 0) }), b)
            try slow.store.updateTodo(todo) { $0.title = "From B" }
            try await syncAll(slow, a)
            #expect(try a.store.board().projects.first?.lists.first?.open.first?.title == "From B")
        }
    }

    // MARK: Interruptions

    /// The database saved the changes, but the answer never arrived.
    @Test func sendingTheSameChangesTwiceDoesNotDuplicateThem() async throws {
        try await withTwoMacs { a, b, server in
            try a.store.createProject(title: "Once")
            _ = try await a.synchronizer.shared.exchange { try a.store.outgoing(to: $0, at: $1) }
            #expect(try a.store.hasPendingChanges())
            let revision = try await server.query("SELECT max(revision)::text FROM my_projects.projects")

            try await syncAll(a, b)
            #expect(try b.store.board().projects.count == 1)
            let revisionAfterwards = try await server.query("SELECT max(revision)::text FROM my_projects.projects")
            #expect(revisionAfterwards == revision)
        }
    }

    /// The connection breaks in the middle of a sync, while it waits for its turn.
    @Test func brokenConnectionLosesNothing() async throws {
        try await withTwoMacs { a, b, server in
            try await a.sync()
            try a.store.createProject(title: "Kept")
            let other = try await server.connect()
            for try await _ in try await other.query("SELECT pg_advisory_lock(7274110)", logger: .quiet) {}

            let sync = Task { try await a.sync() }
            while try await server.query("""
                SELECT count(pg_terminate_backend(pid))::text FROM pg_locks
                WHERE locktype = 'advisory' AND NOT granted
                AND database = (SELECT oid FROM pg_database WHERE datname = current_database())
                """) == "0" { try await Task.sleep(for: .milliseconds(20)) }
            await #expect(throws: (any Error).self) { try await sync.value }
            try await other.close()

            #expect(try a.store.board().projects.count == 1)
            #expect(try a.store.hasPendingChanges())
            try await syncAll(a, b)
            #expect(try b.store.board().projects.map(\.project.title) == ["Kept"])
        }
    }

    /// The network goes away without an error.
    @Test func silentConnectionIsGivenUp() async throws {
        try await withTwoMacs { a, _, server in
            try await a.sync()
            let other = try await server.connect()
            for try await _ in try await other.query("SELECT pg_advisory_lock(7274110)", logger: .quiet) {}
            var shared = a.synchronizer.shared
            shared.timeout = .milliseconds(200)
            await #expect(throws: SyncFailure.unreachable) {
                _ = try await shared.exchange { try a.store.outgoing(to: $0, at: $1) }
            }
            try await other.close()
        }
    }

    // MARK: Other databases

    @Test func newDatabaseReceivesEverything() async throws {
        try await withSharedTodo { a, _, _ in
            try await withTwoMacs { c, _, _ in
                let moved = Mac(a.store, c)
                try await moved.sync()
                try await c.sync()
                #expect(try c.store.board() == a.store.board())
            }
        }
    }

    /// The backup lacks changes that the Macs already know.
    @Test func databaseRestoredFromABackupCatchesUp() async throws {
        try await withTwoMacs { a, b, server in
            let project = try a.store.createProject(title: "Old title")
            try await syncAll(a, b)
            _ = try await server.query("CREATE TABLE backup AS TABLE my_projects.projects")
            let revision = try #require(await server.query("SELECT last_value::text FROM my_projects.revisions"))

            try a.store.updateProject(project.id) { $0.title = "New title" }
            try a.store.createProject(title: "New project")
            try await a.sync()
            _ = try await server.query("TRUNCATE my_projects.projects, my_projects.lists")
            _ = try await server.query("INSERT INTO my_projects.projects TABLE backup")
            _ = try await server.query("SELECT setval('my_projects.revisions', \(revision))::text")

            try await syncAll(a, b)
            #expect(try b.store.board().projects.map(\.project.title) == ["New title", "New project"])
            #expect(try a.store.board() == b.store.board())
        }
    }

    @Test func olderAppRefusesANewerDatabase() async throws {
        try await withTwoMacs { a, _, server in
            try await a.sync()
            _ = try await server.query("INSERT INTO my_projects.schema_migrations VALUES (999)")
            await #expect(throws: SyncFailure.outdatedApp) { try await a.sync() }
        }
    }

    // MARK: Failures

    @Test func failuresAreExplained() async throws {
        try await withTwoMacs { a, _, server in
            func failure(_ settings: DatabaseSettings, _ password: String) async -> SyncFailure? {
                var shared = SharedDatabase(settings: settings, password: password)
                shared.timeout = .seconds(1)
                do {
                    _ = try await shared.exchange { try a.store.outgoing(to: $0, at: $1) }
                    return nil
                } catch {
                    return error as? SyncFailure
                }
            }
            var settings = server.settings
            #expect(await failure(settings, "wrong")
                == .refused("password authentication failed for user \"postgres\""))
            settings.isEncrypted = true
            #expect(await failure(settings, server.password) == .notEncrypted)
            settings.port = 1
            #expect(await failure(settings, server.password) == .unreachable)
        }
    }

    // MARK: Helpers

    private func syncAll(_ first: Mac, _ second: Mac) async throws {
        try await first.sync()
        try await second.sync()
        try await first.sync()
        #expect(try first.store.board() == second.store.board())
    }

    private func withTwoMacs(_ body: (Mac, Mac, TestServer) async throws -> Void) async throws {
        try await TestServer.withDatabase { server in
            try await body(try Mac(LocalStore(database: DatabaseQueue()), server),
                           try Mac(LocalStore(database: DatabaseQueue()), server), server)
        }
    }

    /// Two Macs that both know one to-do.
    private func withSharedTodo(_ body: (Mac, Mac, UUID) async throws -> Void) async throws {
        try await withTwoMacs { a, b, _ in
            try a.store.createProject(title: "Project")
            let list = try #require(a.store.board().projects.first?.lists.first).list
            let todo = try a.store.createTodo(in: list.id, title: "To-do")
            try await syncAll(a, b)
            try await body(a, b, todo.id)
        }
    }
}

/// A local store and its connection to a shared database.
private struct Mac {
    let store: LocalStore
    let synchronizer: Synchronizer

    init(_ store: LocalStore, _ server: TestServer) {
        self.store = store
        synchronizer = Synchronizer(store: store, settings: server.settings, password: server.password)
    }

    /// Uses the same shared database as another Mac.
    init(_ store: LocalStore, _ other: Mac) {
        self.store = store
        synchronizer = Synchronizer(
            store: store, settings: other.synchronizer.shared.settings, password: other.synchronizer.shared.password
        )
    }

    func sync() async throws { try await synchronizer.sync() }
}

struct TestServer: Sendable {
    static let url = ProcessInfo.processInfo.environment["TEST_DATABASE_URL"]

    var settings: DatabaseSettings
    let password: String

    static func withDatabase(_ body: (TestServer) async throws -> Void) async throws {
        let (settings, password) = try #require(DatabaseSettings.parse(url ?? ""))
        let admin = TestServer(settings: settings, password: password)
        var server = admin
        server.settings.database = "test_" + UUID().uuidString.lowercased().replacing("-", with: "")
        _ = try await admin.query("CREATE DATABASE \(server.settings.database)")
        let result = await Result { try await body(server) }
        _ = try await admin.query("DROP DATABASE \(server.settings.database) WITH (FORCE)")
        try result.get()
    }

    func connect() async throws -> PostgresConnection {
        try await PostgresConnection.connect(
            configuration: .init(
                host: settings.host, port: settings.port, username: settings.user, password: password,
                database: settings.database, tls: .disable
            ),
            id: 2, logger: .quiet
        )
    }

    /// Returns the first column of the first row.
    func query(_ sql: String) async throws -> String? {
        let connection = try await connect()
        var result: String?
        do {
            for try await value in try await connection.query(PostgresQuery(unsafeSQL: sql), logger: .quiet)
                .decode(String?.self) where result == nil { result = value }
        } catch {
            try? await connection.close()
            throw error
        }
        try await connection.close()
        return result
    }
}

private extension Result where Failure == any Error {
    init(_ body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}

private extension Logger {
    static let quiet = Logger(label: "test") { _ in SwiftLogNoOpLogHandler() }
}
