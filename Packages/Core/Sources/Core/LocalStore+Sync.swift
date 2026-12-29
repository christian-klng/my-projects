import Foundation
import GRDB

/// What this Mac sends: all rows with pending fields.
struct Outgoing: Sendable {
    /// Rows by table name.
    var rows: [String: [SyncRow]] = [:]
    /// Everything up to this timestamp is included. Later edits stay pending.
    var timestamp: Int64
    /// How far this Mac has received the changes of the shared database.
    var revision: Int64
}

/// What this Mac receives: all rows that changed since its last sync.
struct Incoming: Sendable {
    var rows: [String: [SyncRow]] = [:]
    var revision: Int64
}

extension LocalStore {
    /// Emits the time of the latest unsent change, or `nil` when everything is sent.
    public func pendingChanges() -> AsyncThrowingStream<Int64?, any Error> {
        observe(Self.latestPendingChange)
    }

    public func hasPendingChanges() throws -> Bool {
        try database.read(Self.latestPendingChange) != nil
    }

    private static func latestPendingChange(_ db: Database) throws -> Int64? {
        try Int64.fetchOne(db, sql: "SELECT MAX(changed_at) FROM field_versions WHERE is_pending = 1")
    }

    /// Collects what has to be sent to a shared database.
    ///
    /// - Parameter revision: The current revision there. If it is behind what this Mac has already
    ///   seen, the database was restored from a backup.
    func outgoing(to databaseId: String, at revision: Int64) throws -> Outgoing {
        try database.write { db in
            var seen: Int64 = try SyncState.get(.revision, db) ?? 0
            if try SyncState.get(.databaseId, db) != databaseId || seen > revision {
                // This database may lack anything, so compare all fields again.
                try db.execute(sql: "UPDATE field_versions SET is_pending = 1")
                try SyncState.set(.databaseId, databaseId, db)
                try SyncState.set(.revision, 0, db)
                seen = 0
            }
            var outgoing = Outgoing(timestamp: try SyncState.get(.lastTimestamp, db) ?? 0, revision: seen)
            for table in SyncTable.all {
                let ids = try String.fetchAll(db, sql: """
                    SELECT DISTINCT row_id FROM field_versions WHERE is_pending = 1 AND table_name = ?
                    """, arguments: [table.name])
                outgoing.rows[table.name] = try ids.compactMap { try Self.row($0, in: table, db) }
            }
            return outgoing
        }
    }

    /// Saves what came back and marks what was sent as done, in one transaction.
    func apply(_ incoming: Incoming, confirming sent: Outgoing) throws {
        try database.write { db in
            var latest: Int64 = try SyncState.get(.lastTimestamp, db) ?? 0
            for table in SyncTable.all {
                for row in incoming.rows[table.name] ?? [] {
                    try Self.merge(row, into: table, db)
                    latest = max(latest, row.versions.values.map(\.at).max() ?? 0)
                }
            }
            try db.execute(
                sql: "UPDATE field_versions SET is_pending = 0 WHERE changed_at <= ?", arguments: [sent.timestamp]
            )
            // An edit made after seeing a change always counts as later than that change.
            try SyncState.set(.lastTimestamp, latest, db)
            try SyncState.set(.revision, incoming.revision, db)
        }
    }

    private static func row(_ id: String, in table: SyncTable, _ db: Database) throws -> SyncRow? {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM \(table.name) WHERE id = ?", arguments: [id])
        else { return nil }
        let versions = try Row.fetchAll(db, sql: """
            SELECT column_name, changed_at, changed_by FROM field_versions WHERE table_name = ? AND row_id = ?
            """, arguments: [table.name, id])
        return SyncRow(
            id: id,
            values: Dictionary(uniqueKeysWithValues: table.columns.map { ($0.name, $0.kind.json(row[$0.name])) }),
            versions: Dictionary(uniqueKeysWithValues: versions.map {
                ($0["column_name"], FieldVersion(at: $0["changed_at"], by: $0["changed_by"]))
            })
        )
    }

    private static func merge(_ incoming: SyncRow, into table: SyncTable, _ db: Database) throws {
        let current = try row(incoming.id, in: table, db)
        var merged = current ?? SyncRow(id: incoming.id, values: incoming.values, versions: [:])
        guard merged.merge(incoming) else { return }

        let names = ["id"] + table.columns.map(\.name)
        let values = [incoming.id.databaseValue]
            + table.columns.map { $0.kind.databaseValue(merged.values[$0.name] ?? .null) }
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO \(table.name) (\(names.joined(separator: ", ")))
                VALUES (\(names.map { _ in "?" }.joined(separator: ", ")))
                """,
            arguments: StatementArguments(values)
        )
        for (column, version) in merged.versions where version != current?.versions[column] {
            try version.save(table: table.name, row: incoming.id, column: column, isPending: false, db)
        }
    }
}
