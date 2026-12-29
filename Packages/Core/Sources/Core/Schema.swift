import Foundation
import GRDB

/// A record whose changes are sent to the shared database.
///
/// Column names are the same here and in PostgreSQL.
protocol SyncedRecord: Codable, FetchableRecord, PersistableRecord, Identifiable<UUID>, Sendable {
    var position: Double { get set }
    var deletedAt: Date? { get set }
}

extension SyncedRecord {
    public static var databaseColumnEncodingStrategy: DatabaseColumnEncodingStrategy { .convertToSnakeCase }
    public static var databaseColumnDecodingStrategy: DatabaseColumnDecodingStrategy { .convertFromSnakeCase }
    public static func databaseUUIDEncodingStrategy(for column: String) -> DatabaseUUIDEncodingStrategy {
        .lowercaseString
    }

    /// Rows that are not deleted, in the order the user chose. The id breaks ties, because two Macs
    /// can pick the same position while offline.
    static func live() -> QueryInterfaceRequest<Self> {
        filter(Column("deleted_at") == nil).order(Column("position"), Column("id"))
    }
}

extension Project: SyncedRecord {
    public static let databaseTableName = "projects"
}

extension TodoList: SyncedRecord {
    public static let databaseTableName = "lists"

    static func live(in projectId: UUID) -> QueryInterfaceRequest<Self> {
        live().filter(Column("project_id") == projectId.databaseText)
    }
}

extension Todo: SyncedRecord {
    public static let databaseTableName = "todos"

    static func open(in listId: UUID) -> QueryInterfaceRequest<Self> {
        live().filter(Column("list_id") == listId.databaseText).filter(Column("completed_at") == nil)
    }
}

extension UUID {
    /// The form in which ids are stored.
    var databaseText: String { uuidString.lowercased() }
}

extension ProjectColor: DatabaseValueConvertible {
    /// Falls back to gray for colors that a newer app version stored.
    public static func fromDatabaseValue(_ value: DatabaseValue) -> ProjectColor? {
        String.fromDatabaseValue(value).map { ProjectColor(rawValue: $0) ?? .gray }
    }
}

enum Schema {
    /// Never change a migration that has been released. Add a new one instead.
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        // There are no foreign keys, because synced rows can arrive before the row they belong to.
        migrator.registerMigration("v1") { db in
            try db.create(table: "projects") { table in
                table.primaryKey("id", .text)
                table.column("title", .text).notNull()
                table.column("color", .text).notNull()
                table.column("symbol", .text).notNull()
                table.column("logo", .blob)
                table.column("github_repo", .text)
                table.column("position", .double).notNull()
                table.column("created_at", .datetime).notNull()
                table.column("deleted_at", .datetime)
            }
            try db.create(table: "lists") { table in
                table.primaryKey("id", .text)
                table.column("project_id", .text).notNull().indexed()
                table.column("title", .text).notNull()
                table.column("position", .double).notNull()
                table.column("created_at", .datetime).notNull()
                table.column("deleted_at", .datetime)
            }
            try db.create(table: "todos") { table in
                table.primaryKey("id", .text)
                table.column("list_id", .text).notNull().indexed()
                table.column("title", .text).notNull()
                table.column("emoji", .text)
                table.column("is_urgent", .boolean).notNull()
                table.column("position", .double).notNull()
                table.column("completed_at", .datetime)
                table.column("created_at", .datetime).notNull()
                table.column("deleted_at", .datetime)
            }
            // When and on which Mac each field was last changed. Pending fields still have to be sent.
            try db.create(table: "field_versions") { table in
                table.column("table_name", .text).notNull()
                table.column("row_id", .text).notNull()
                table.column("column_name", .text).notNull()
                table.column("changed_at", .integer).notNull()
                table.column("changed_by", .text).notNull()
                table.column("is_pending", .boolean).notNull()
                table.primaryKey(["table_name", "row_id", "column_name"])
            }
            try db.create(
                index: "pending_field_versions", on: "field_versions", columns: ["changed_at"],
                condition: Column("is_pending") == true
            )
            try db.create(table: "sync_state") { table in
                table.primaryKey("key", .text)
                table.column("value").notNull()
            }
            try SyncState.set(.deviceId, UUID().databaseText, db)
        }
        return migrator
    }
}
