import Testing
@testable import Core

@Test func connectionUrlIsParsed() throws {
    let (settings, password) = try #require(
        DatabaseSettings.parse(" postgres://app:p%40ss@db.example.com:6543/projects?sslmode=require\n")
    )
    #expect(settings.host == "db.example.com")
    #expect(settings.port == 6543)
    #expect(settings.user == "app")
    #expect(settings.database == "projects")
    #expect(settings.isEncrypted)
    #expect(password == "p@ss")
}

@Test func connectionUrlCanTurnOffEncryption() throws {
    let (settings, _) = try #require(DatabaseSettings.parse("postgresql://app@localhost/projects?sslmode=disable"))
    #expect(settings.port == 5432)
    #expect(!settings.isEncrypted)
}

@Test(arguments: ["", "db.example.com", "https://example.com/projects"])
func otherTextIsNotAConnectionUrl(_ text: String) {
    #expect(DatabaseSettings.parse(text) == nil)
}

@Test(arguments: [(0, 5), (1, 5), (2, 10), (3, 20), (7, 300), (1000, 300)])
func retriesSlowDown(failures: Int, seconds: Int) {
    #expect(Synchronizer.retryDelay(afterFailures: failures) == .seconds(seconds))
}
