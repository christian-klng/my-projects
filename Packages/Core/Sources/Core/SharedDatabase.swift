import Foundation
import Logging
import NIOSSL
import PostgresNIO

public enum SyncFailure: LocalizedError, Equatable {
    case unreachable
    case notTrusted
    case notEncrypted
    case refused(String)
    /// A newer version of the app has changed the database.
    case outdatedApp

    public var errorDescription: String? {
        switch self {
        case .unreachable: "The database cannot be reached."
        case .notTrusted: "The certificate of the database is not trusted."
        case .notEncrypted: "The database does not offer an encrypted connection."
        case .refused(let message): message
        case .outdatedApp: "The database needs a newer version of this app."
        }
    }
}

/// The PostgreSQL database that all Macs sync with.
struct SharedDatabase: Sendable {
    let settings: DatabaseSettings
    let password: String
    /// A connection that takes longer is given up, because a lost network often shows no error.
    var timeout = Duration.seconds(60)

    /// Sends and receives changes in one transaction.
    ///
    /// Macs take turns. That keeps the revisions in the order in which they become visible, so no Mac
    /// can miss a change. Sending the same rows twice changes nothing.
    ///
    /// - Parameter collect: Returns what to send, given the id and the current revision of the database.
    func exchange(
        _ collect: @Sendable (_ databaseId: String, _ revision: Int64) throws -> Outgoing
    ) async throws -> (sent: Outgoing, received: Incoming) {
        try await withConnection { connection in
            try await connection.run("BEGIN")
            try await connection.run("SELECT pg_advisory_xact_lock(7274110)")
            try await migrate(connection)

            let databaseId = try await connection.first("SELECT id::text FROM my_projects.installation")
            let revision = try await connection.first("SELECT last_value::text FROM my_projects.revisions")
            let sent = try collect(databaseId, Int64(revision) ?? 0)
            for table in SyncTable.all {
                try await send(sent.rows[table.name] ?? [], to: table, connection)
            }
            var received = Incoming(revision: sent.revision)
            for table in SyncTable.all {
                let rows = try await fetch(
                    table, "revision > \(sent.revision) ORDER BY revision", PostgresBindings(), connection
                )
                received.rows[table.name] = rows
                received.revision = max(received.revision, rows.last?.revision ?? 0)
            }
            try await connection.run("COMMIT")
            return (sent, received)
        }
    }

    // MARK: Rows

    private func send(_ rows: [SyncRow], to table: SyncTable, _ connection: PostgresConnection) async throws {
        guard !rows.isEmpty else { return }
        var ids = PostgresBindings()
        ids.append(rows.map(\.id))
        let known = Dictionary(
            uniqueKeysWithValues: try await fetch(table, "id = ANY($1::text[]::uuid[])", ids, connection)
                .map { ($0.id, $0) }
        )
        let changed = rows.compactMap { row -> SyncRow? in
            guard var merged = known[row.id] else { return row }
            return merged.merge(row) ? merged : nil
        }
        guard !changed.isEmpty else { return }

        let names = table.columns.map(\.name)
        let values = names.map { name in
            // Dates travel as UTC without a time zone.
            table.columns.first { $0.name == name }?.kind == .date
                ? "(r.values->>'\(name)')::timestamp AT TIME ZONE 'UTC'"
                : "(r.values->>'\(name)')::\(table.type(of: name))"
        }
        var json = PostgresBindings()
        json.append(String(decoding: try JSONEncoder().encode(changed), as: UTF8.self))
        try await connection.run("""
            INSERT INTO my_projects.\(table.name) (id, \(names.joined(separator: ", ")), versions, revision)
            SELECT r.id, \(values.joined(separator: ", ")), r.versions, nextval('my_projects.revisions')
            FROM jsonb_to_recordset($1::text::jsonb) AS r(id uuid, values jsonb, versions jsonb)
            ON CONFLICT (id) DO UPDATE SET
            \((names + ["versions", "revision"]).map { "\($0) = excluded.\($0)" }.joined(separator: ", "))
            """, json)
    }

    private func fetch(
        _ table: SyncTable, _ condition: String, _ bindings: PostgresBindings, _ connection: PostgresConnection
    ) async throws -> [SyncRow] {
        let values = table.columns.map { column in
            let value = switch column.kind {
            case .date: "to_char(\(column.name) AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.MS')"
            case .data: "'\\x' || encode(\(column.name), 'hex')"
            default: column.name
            }
            return "'\(column.name)', \(value)"
        }
        let query = PostgresQuery(unsafeSQL: """
            SELECT jsonb_build_object('id', id, 'values', jsonb_build_object(\(values.joined(separator: ", "))),
            'versions', versions, 'revision', revision)::text
            FROM my_projects.\(table.name) WHERE \(condition)
            """, binds: bindings)
        var rows: [SyncRow] = []
        for try await json in try await connection.query(query, logger: .silent).decode(String.self) {
            rows.append(try JSONDecoder().decode(SyncRow.self, from: Data(json.utf8)))
        }
        return rows
    }

    // MARK: Schema

    /// The tables live in their own schema, so they cannot collide with those of another app.
    /// Never change a migration that has been released. Add a new one instead.
    private static let migrations: [[String]] = [
        [
            "CREATE TABLE my_projects.installation (id uuid NOT NULL)",
            "INSERT INTO my_projects.installation VALUES (gen_random_uuid())",
            "CREATE SEQUENCE my_projects.revisions",
        ] + SyncTable.all.flatMap { table in
            let columns = table.columns.map { column in
                "\(column.name) \(table.type(of: column.name))\(table.optional.contains(column.name) ? "" : " NOT NULL")"
            }
            return [
                """
                CREATE TABLE my_projects.\(table.name) (id uuid PRIMARY KEY, \(columns.joined(separator: ", ")),
                versions jsonb NOT NULL, revision bigint NOT NULL)
                """,
                "CREATE INDEX ON my_projects.\(table.name) (revision)",
            ]
        },
    ]

    private func migrate(_ connection: PostgresConnection) async throws {
        let exists = try await connection.first(
            "SELECT (to_regclass('my_projects.schema_migrations') IS NOT NULL)::text"
        )
        if exists != "true" {
            try await connection.run("CREATE SCHEMA IF NOT EXISTS my_projects")
            try await connection.run("""
                CREATE TABLE my_projects.schema_migrations
                (version integer PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())
                """)
        }
        let version = Int(try await connection.first(
            "SELECT coalesce(max(version), 0)::text FROM my_projects.schema_migrations"
        )) ?? 0
        guard version <= Self.migrations.count else { throw SyncFailure.outdatedApp }
        for (index, statements) in Self.migrations.enumerated().dropFirst(version) {
            for statement in statements { try await connection.run(statement) }
            try await connection.run("INSERT INTO my_projects.schema_migrations VALUES (\(index + 1))")
        }
    }

    // MARK: Connection

    /// Each sync uses its own connection, so there is none that sleep or a new network could break.
    /// Closing it undoes an unfinished transaction.
    private func withConnection<Result>(
        _ body: (PostgresConnection) async throws -> Result
    ) async throws -> Result {
        do {
            let connection = try await PostgresConnection.connect(
                configuration: try configuration(), id: 1, logger: .silent
            )
            let watchdog = Task {
                try await Task.sleep(for: timeout)
                try await connection.close()
            }
            defer { watchdog.cancel() }
            do {
                let result = try await body(connection)
                try? await connection.close()
                return result
            } catch {
                try? await connection.close()
                throw error
            }
        } catch {
            throw Self.failure(for: error)
        }
    }

    private func configuration() throws -> PostgresConnection.Configuration {
        var tls = PostgresConnection.Configuration.TLS.disable
        if settings.isEncrypted {
            var configuration = TLSConfiguration.makeClientConfiguration()
            if let certificate = settings.certificate {
                // Only this authority is trusted. Certificates of self-hosted databases often do not
                // name the public host, so the name is not compared.
                configuration.trustRoots = .certificates(try NIOSSLCertificate.fromPEMBytes(Array(certificate.utf8)))
                configuration.certificateVerification = .noHostnameVerification
            }
            tls = .require(try NIOSSLContext(configuration: configuration))
        }
        var configuration = PostgresConnection.Configuration(
            host: settings.host, port: settings.port, username: settings.user, password: password,
            database: settings.database, tls: tls
        )
        configuration.options.connectTimeout = .nanoseconds(Int64(min(timeout, .seconds(10)) / .nanoseconds(1)))
        return configuration
    }

    private static func failure(for error: any Error) -> any Error {
        if isCertificateError(error) { return SyncFailure.notTrusted }
        guard let error = error as? PSQLError else { return error }
        if let underlying = error.underlying, isCertificateError(underlying) { return SyncFailure.notTrusted }
        switch error.code {
        case .server: return SyncFailure.refused(error.serverInfo?[.message] ?? "The database refused the request.")
        case .sslUnsupported: return SyncFailure.notEncrypted
        case .authMechanismRequiresPassword, .saslError, .unsupportedAuthMechanism:
            return SyncFailure.refused("The database refused the user or the password.")
        default: return SyncFailure.unreachable
        }
    }

    private static func isCertificateError(_ error: any Error) -> Bool {
        error is NIOSSLError || error is NIOSSLExtraError || error is BoringSSLError
    }
}

private extension SyncTable {
    /// Columns that can be empty.
    var optional: Set<String> { ["logo", "github_repo", "emoji", "completed_at", "deleted_at"] }

    /// The PostgreSQL type of a column.
    func type(of column: String) -> String {
        switch columns.first(where: { $0.name == column })?.kind {
        case .uuid: "uuid"
        case .number: "double precision"
        case .bool: "boolean"
        case .date: "timestamptz"
        case .data: "bytea"
        case .text, nil: "text"
        }
    }
}

private extension PostgresConnection {
    func run(_ sql: String, _ bindings: PostgresBindings = PostgresBindings()) async throws {
        for try await _ in try await query(PostgresQuery(unsafeSQL: sql, binds: bindings), logger: .silent) {}
    }

    /// The first column of the first row.
    func first(_ sql: String) async throws -> String {
        for try await value in try await query(PostgresQuery(unsafeSQL: sql), logger: .silent).decode(String.self) {
            return value
        }
        throw SyncFailure.refused("The database is not set up correctly.")
    }
}

private extension Logger {
    /// Errors are thrown, and logs could contain the user's data.
    static let silent = Logger(label: "my-projects") { _ in SwiftLogNoOpLogHandler() }
}
