import Foundation

/// How to reach the shared PostgreSQL database. The password is kept separately.
public struct DatabaseSettings: Codable, Equatable, Sendable {
    public var host = ""
    public var port = 5432
    public var database = ""
    public var user = ""
    /// Without encryption, everyone on the network path can read the data.
    public var isEncrypted = true
    /// A certificate authority in PEM format, for servers whose certificate is not publicly trusted.
    public var certificate: String?

    public init() {}

    public var isComplete: Bool { !host.isEmpty && !database.isEmpty && !user.isEmpty }

    /// Reads a connection URL such as `postgres://user:password@host:5432/database`.
    public static func parse(_ text: String) -> (settings: DatabaseSettings, password: String)? {
        guard let url = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["postgres", "postgresql"].contains(url.scheme), let host = url.host, !host.isEmpty
        else { return nil }
        var settings = DatabaseSettings()
        settings.host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        settings.port = url.port ?? 5432
        settings.user = url.user ?? ""
        settings.database = String(url.path.dropFirst())
        settings.isEncrypted = url.queryItems?.first { $0.name == "sslmode" }?.value != "disable"
        return (settings, url.password ?? "")
    }
}
