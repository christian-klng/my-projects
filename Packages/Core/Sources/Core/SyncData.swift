import Foundation
import GRDB

/// The latest change to a field. When two Macs changed the same field, the greater version wins.
struct FieldVersion: Codable, Comparable, Sendable {
    /// Milliseconds since 1970.
    let at: Int64
    /// Id of the Mac that made the change.
    let by: String

    static func < (left: Self, right: Self) -> Bool { (left.at, left.by) < (right.at, right.by) }

    func save(table: String, row: String, column: String, isPending: Bool, _ db: Database) throws {
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO field_versions
                (table_name, row_id, column_name, changed_at, changed_by, is_pending) VALUES (?, ?, ?, ?, ?, ?)
                """,
            arguments: [table, row, column, at, by, isPending]
        )
    }
}

/// A row on its way between this Mac and the shared database.
struct SyncRow: Codable, Equatable, Sendable {
    let id: String
    var values: [String: JSONValue]
    var versions: [String: FieldVersion]
    /// Counts up with every change in the shared database.
    var revision: Int64 = 0

    /// Takes over every field that is newer in the other row. Returns whether there was one.
    mutating func merge(_ other: SyncRow) -> Bool {
        var hasChanged = false
        for (column, version) in other.versions where versions[column].map({ $0 < version }) ?? true {
            values[column] = other.values[column] ?? .null
            versions[column] = version
            hasChanged = true
        }
        return hasChanged
    }
}

enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String)

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        }
    }
}

/// The columns of a synced table, and how their values travel as JSON.
struct SyncTable: Sendable {
    enum Kind { case text, uuid, number, bool, date, data }

    let name: String
    let columns: [(name: String, kind: Kind)]

    static let all = [
        SyncTable(name: "projects", columns: [
            ("title", .text), ("color", .text), ("symbol", .text), ("logo", .data), ("github_repo", .text),
            ("position", .number), ("created_at", .date), ("deleted_at", .date),
        ]),
        SyncTable(name: "lists", columns: [
            ("project_id", .uuid), ("title", .text), ("position", .number), ("created_at", .date),
            ("deleted_at", .date),
        ]),
        SyncTable(name: "todos", columns: [
            ("list_id", .uuid), ("title", .text), ("emoji", .text), ("is_urgent", .bool),
            ("position", .number), ("completed_at", .date), ("created_at", .date), ("deleted_at", .date),
        ]),
    ]
}

extension SyncTable.Kind {
    func json(_ value: DatabaseValue) -> JSONValue {
        if value.isNull { return .null }
        switch self {
        case .number: return Double.fromDatabaseValue(value).map(JSONValue.number) ?? .null
        case .bool: return Bool.fromDatabaseValue(value).map(JSONValue.bool) ?? .null
        case .data:
            let data = Data.fromDatabaseValue(value) ?? Data()
            return .string("\\x" + data.map { String(format: "%02x", $0) }.joined())
        case .text, .uuid, .date:
            // PostgreSQL cannot store null characters. One in a pasted text must not block the sync.
            return .string((String.fromDatabaseValue(value) ?? "").replacing("\0", with: ""))
        }
    }

    func databaseValue(_ json: JSONValue) -> DatabaseValue {
        switch (self, json) {
        case (.data, .string(let value)): Data(hex: value.dropFirst(2)).databaseValue
        case (_, .null): .null
        case (_, .bool(let value)): value.databaseValue
        case (_, .number(let value)): value.databaseValue
        case (_, .string(let value)): value.databaseValue
        }
    }
}

private extension Data {
    init(hex: Substring) {
        let digits = hex.utf8.map { UInt8($0 >= 97 ? $0 - 87 : $0 - 48) }
        self.init(stride(from: 0, to: digits.count - 1, by: 2).map { digits[$0] << 4 | digits[$0 + 1] })
    }
}

/// Values the sync remembers between runs.
enum SyncState {
    enum Key: String {
        case deviceId = "device_id"
        /// The greatest version this Mac has made or seen.
        case lastTimestamp = "last_timestamp"
        /// The shared database this Mac last synced with, and how far it got there.
        case databaseId = "database_id"
        case revision
    }

    static func get<Value: DatabaseValueConvertible>(_ key: Key, _ db: Database) throws -> Value? {
        try Value.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = ?", arguments: [key.rawValue])
    }

    static func set(_ key: Key, _ value: some DatabaseValueConvertible, _ db: Database) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)", arguments: [key.rawValue, value]
        )
    }
}
