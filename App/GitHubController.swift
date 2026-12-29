import Core
import Foundation

/// Loads the GitHub status of all linked repositories and keeps the last answers for offline use.
@Observable
final class GitHubController {
    private struct Entry: Codable {
        var status: RepositoryStatus
        var loadedAt: Date
    }

    /// The last known status of each repository, by `owner/name`.
    private var entries: [String: Entry] = [:]
    /// Why the latest update of a repository failed.
    private var failures: [String: GitHubFailure] = [:]
    private var lastAttempts: [String: Date] = [:]

    private(set) var token = ""
    /// Changes with every new token, so that all repositories are loaded again.
    private(set) var tokenVersion = 0

    private let cacheFile: URL
    private static let account = "github"

    init(cacheFile: URL) {
        self.cacheFile = cacheFile
        token = (try? Keychain.password(for: Self.account)) ?? ""
        if let data = try? Data(contentsOf: cacheFile),
           let entries = try? JSONDecoder().decode([String: Entry].self, from: data) {
            self.entries = entries
        }
    }

    func status(of repository: String) -> RepositoryStatus? { entries[repository]?.status }

    /// Being offline is no failure worth showing, because the last answers are still there.
    func failure(of repository: String) -> GitHubFailure? {
        let failure = failures[repository]
        return failure == .unreachable && entries[repository] != nil ? nil : failure
    }

    /// Saves the token, or removes it when it is empty.
    func setToken(_ token: String) throws {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token != self.token else { return }
        try Keychain.setPassword(token.isEmpty ? nil : token, for: Self.account)
        self.token = token
        lastAttempts = [:]
        for repository in entries.keys { entries[repository]?.loadedAt = .distantPast }
        tokenVersion += 1
    }

    /// Updates the repositories regularly until the task is canceled.
    func keepUpdated(_ repositories: Set<String>) async {
        let client = GitHubClient(token: token)
        let interval = client.updateInterval(repositories: repositories.count)
        while !Task.isCancelled {
            for repository in repositories.sorted() where isDue(repository, interval: interval) {
                await update(repository, client: client)
                if Task.isCancelled { return }
            }
            try? await Task.sleep(for: .seconds(60))
        }
    }

    private func isDue(_ repository: String, interval: TimeInterval) -> Bool {
        // Without a connection, try again soon.
        let wait = failures[repository] == .unreachable ? 120 : interval
        let latest = max(entries[repository]?.loadedAt ?? .distantPast, lastAttempts[repository] ?? .distantPast)
        // The clock can also have been set back.
        return abs(latest.timeIntervalSinceNow) >= wait
    }

    private func update(_ repository: String, client: GitHubClient) async {
        do {
            let status = try await client.status(of: repository)
            guard !Task.isCancelled else { return }
            entries[repository] = Entry(status: status, loadedAt: .now)
            failures[repository] = nil
            // The cache only saves a request, so a failure to write it does not matter.
            try? JSONEncoder().encode(entries).write(to: cacheFile, options: .atomic)
        } catch {
            guard !Task.isCancelled else { return }
            failures[repository] = error as? GitHubFailure ?? .unreachable
        }
        lastAttempts[repository] = .now
    }
}
