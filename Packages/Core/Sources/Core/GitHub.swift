import Foundation

/// What a project shows about its GitHub repository.
public struct RepositoryStatus: Codable, Equatable, Sendable {
    public enum Checks: String, Codable, Sendable { case passing, failing, running }

    /// The tag of the latest release.
    public var release: String?
    /// The latest commit on the default branch.
    public var lastCommit: Date?
    public var openIssues: Int
    /// `nil` when the token has no access to pull requests.
    public var openPullRequests: Int?
    /// The GitHub Actions for the latest commit. `nil` when there are none.
    public var checks: Checks?

    /// Full days since the latest commit.
    public func daysSinceLastCommit(now: Date) -> Int? {
        lastCommit.map { max(0, Int(now.timeIntervalSince($0) / 86400)) }
    }
}

public enum GitHubFailure: LocalizedError, Equatable {
    case notFound
    case invalidToken
    case tooManyRequests
    case unreachable

    public var errorDescription: String? {
        switch self {
        case .notFound: "This repository does not exist, or the GitHub token has no access to it."
        case .invalidToken: "The GitHub token is not valid."
        case .tooManyRequests: "GitHub allows no more requests for now. A token raises the limit."
        case .unreachable: "GitHub cannot be reached."
        }
    }
}

public struct GitHubClient: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    /// How often `status(of:)` asks GitHub for one repository.
    private static let requestsPerStatus = 5
    /// GitHub allows 60 requests per hour without a token. This leaves some for other apps.
    private static let hourlyRequestsWithoutToken = 50

    private let token: String?
    private let transport: Transport

    public init(token: String?) {
        // Keeps answers about private repositories out of the cache on disk.
        let session = URLSession(configuration: .ephemeral)
        self.init(token: token) { request in
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw GitHubFailure.unreachable }
            return (data, response)
        }
    }

    init(token: String?, transport: @escaping Transport) {
        self.token = token.flatMap { $0.isEmpty ? nil : $0 }
        self.transport = transport
    }

    /// Reads `owner/name` from a name or from an address such as `https://github.com/owner/name.git`.
    public static func repository(from text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = /(?:(?:https?:\/\/)?(?:www\.)?github\.com\/|git@github\.com:)?([A-Za-z0-9-]+)\/([A-Za-z0-9._-]+?)(?:\.git)?(?:\/.*)?/
        guard let match = text.wholeMatch(of: pattern) else { return nil }
        let name = "\(match.1)/\(match.2)"
        return name.hasSuffix("/.") || name.hasSuffix("/..") ? nil : name
    }

    /// How long to wait between two updates, so that the hourly limit is never reached.
    public func updateInterval(repositories count: Int) -> TimeInterval {
        let shortest: TimeInterval = 15 * 60
        guard token == nil else { return shortest }
        return max(shortest, Double(count * Self.requestsPerStatus) / Double(Self.hourlyRequestsWithoutToken) * 3600)
    }

    /// - Parameter repository: `owner/name`
    public func status(of repository: String) async throws -> RepositoryStatus {
        struct Repository: Decodable { let defaultBranch: String, openIssuesCount: Int }
        struct Release: Decodable { let tagName: String }
        struct Commit: Decodable {
            struct Details: Decodable { let committer: Signature }
            struct Signature: Decodable { let date: Date }
            let sha: String, commit: Details
        }

        guard let details: Repository = try await get(repository)?.value else { throw GitHubFailure.notFound }
        async let release: Response<Release>? = get("\(repository)/releases/latest")
        async let pullRequests = openPullRequests(of: repository)
        let commit: Commit? = try await get(
            "\(repository)/commits", ["sha": details.defaultBranch, "per_page": "1"], as: [Commit].self
        )?.value.first
        let checks: RepositoryStatus.Checks? = if let commit {
            try await self.checks(of: repository, commit: commit.sha)
        } else { nil }

        let pullRequestCount = try await pullRequests
        return RepositoryStatus(
            release: try await release?.value.tagName,
            lastCommit: commit?.commit.committer.date,
            // GitHub counts pull requests as issues.
            openIssues: max(0, details.openIssuesCount - (pullRequestCount ?? 0)),
            openPullRequests: pullRequestCount,
            checks: checks
        )
    }

    private func openPullRequests(of repository: String) async throws -> Int? {
        struct PullRequest: Decodable {}
        guard let response = try await get(
            "\(repository)/pulls", ["state": "open", "per_page": "1"], as: [PullRequest].self
        ) else { return nil }
        // With one item per page, the number of the last page is the number of items.
        let link = response.headers.value(forHTTPHeaderField: "Link") ?? ""
        if let match = link.firstMatch(of: /[?&]page=(\d+)[^>]*>; rel="last"/) { return Int(match.1) }
        return response.value.count
    }

    private func checks(of repository: String, commit: String) async throws -> RepositoryStatus.Checks? {
        struct Runs: Decodable {
            struct Run: Decodable { let workflowId: Int, runNumber: Int, status: String, conclusion: String? }
            let workflowRuns: [Run]
        }
        guard let runs = try await get(
            "\(repository)/actions/runs", ["head_sha": commit, "per_page": "50"], as: Runs.self
        )?.value.workflowRuns, !runs.isEmpty else { return nil }
        // Only the latest run of each workflow matters.
        let latest = Dictionary(grouping: runs, by: \.workflowId).values
            .compactMap { $0.max { $0.runNumber < $1.runNumber } }
        if latest.contains(where: { $0.status != "completed" }) { return .running }
        let isPassing = latest.allSatisfy { ["success", "skipped", "neutral"].contains($0.conclusion) }
        return isPassing ? .passing : .failing
    }

    // MARK: Requests

    private struct Response<Value: Sendable>: Sendable {
        let value: Value
        let headers: HTTPURLResponse
    }

    /// Returns `nil` for things that do not exist or that the token must not see.
    private func get<Value: Decodable & Sendable>(
        _ path: String, _ query: [String: String] = [:], as type: Value.Type = Value.self
    ) async throws -> Response<Value>? {
        var url = URLComponents(string: "https://api.github.com/repos/\(path)")!
        if !query.isEmpty { url.queryItems = query.sorted { $0.key < $1.key }.map(URLQueryItem.init) }
        var request = URLRequest(url: url.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let data: Data, response: HTTPURLResponse
        do {
            (data, response) = try await transport(request)
        } catch {
            throw GitHubFailure.unreachable
        }
        switch response.statusCode {
        case 200..<300:
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            decoder.dateDecodingStrategy = .iso8601
            return Response(value: try decoder.decode(Value.self, from: data), headers: response)
        case 401: throw GitHubFailure.invalidToken
        case 429: throw GitHubFailure.tooManyRequests
        case 403 where response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0"
            || response.value(forHTTPHeaderField: "Retry-After") != nil:
            throw GitHubFailure.tooManyRequests
        // 409 is an empty repository.
        case 403, 404, 409: return nil
        default: throw GitHubFailure.unreachable
        }
    }
}
