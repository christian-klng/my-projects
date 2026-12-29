import Foundation
import Synchronization
import Testing
@testable import Core

struct GitHubTests {
    private static let repository = #"{"default_branch":"main","open_issues_count":7}"#
    private static let commits = #"[{"sha":"abc","commit":{"committer":{"date":"2026-12-25T12:00:00Z"}}}]"#

    @Test func statusCombinesAllAnswers() async throws {
        let client = client([
            "": .init(Self.repository),
            "/releases/latest": .init(#"{"tag_name":"v1.2.0"}"#),
            "/commits": .init(Self.commits),
            "/pulls": .init("[{}]", headers: ["Link": """
                <https://api.github.com/repositories/1/pulls?state=open&per_page=1&page=2>; rel="next", \
                <https://api.github.com/repositories/1/pulls?state=open&per_page=1&page=3>; rel="last"
                """]),
            "/actions/runs": .init(runs((1, 1, "completed", "success"))),
        ])
        let status = try await client.status(of: "owner/name")
        #expect(status == RepositoryStatus(
            release: "v1.2.0", lastCommit: try Date("2026-12-25T12:00:00Z", strategy: .iso8601),
            openIssues: 4, openPullRequests: 3, checks: .passing
        ))
        #expect(status.daysSinceLastCommit(now: try Date("2026-12-29T11:00:00Z", strategy: .iso8601)) == 3)
    }

    /// A new repository has no releases, no commits and no actions.
    @Test func emptyRepositoryHasAStatus() async throws {
        let client = client([
            "": .init(#"{"default_branch":"main","open_issues_count":0}"#),
            "/commits": .init("{}", code: 409), "/pulls": .init("[]"),
        ])
        #expect(try await client.status(of: "owner/name")
            == RepositoryStatus(openIssues: 0, openPullRequests: 0))
    }

    /// A token can lack single permissions.
    @Test func missingPermissionsOnlyHideTheirPart() async throws {
        let client = client([
            "": .init(Self.repository), "/commits": .init(Self.commits),
            "/pulls": .init("{}", code: 403), "/actions/runs": .init("{}", code: 403),
        ])
        let status = try await client.status(of: "owner/name")
        #expect(status.lastCommit != nil)
        #expect(status.openIssues == 7)
        #expect(status.openPullRequests == nil)
        #expect(status.checks == nil)
    }

    @Test(arguments: [
        ([(1, 1, "completed", "failure"), (1, 2, "completed", "success")], RepositoryStatus.Checks.passing),
        ([(1, 1, "completed", "success"), (2, 1, "completed", "failure")], .failing),
        ([(1, 1, "completed", "success"), (2, 1, "queued", nil)], .running),
        ([(1, 1, "completed", "cancelled")], .failing),
        ([(1, 1, "completed", "skipped")], .passing),
    ] as [([(Int, Int, String, String?)], RepositoryStatus.Checks)])
    func checksUseTheLatestRunOfEachWorkflow(
        _ runs: [(Int, Int, String, String?)], _ expected: RepositoryStatus.Checks
    ) async throws {
        let client = client([
            "": .init(Self.repository), "/commits": .init(Self.commits), "/pulls": .init("[]"),
            "/actions/runs": .init(self.runs(runs)),
        ])
        #expect(try await client.status(of: "owner/name").checks == expected)
    }

    @Test(arguments: [
        (Answer("{}", code: 404), GitHubFailure.notFound),
        (Answer("{}", code: 401), .invalidToken),
        (Answer("{}", code: 403, headers: ["X-RateLimit-Remaining": "0"]), .tooManyRequests),
        (Answer("{}", code: 429), .tooManyRequests),
        (Answer("{}", code: 502), .unreachable),
    ])
    private func failuresAreExplained(answer: Answer, failure: GitHubFailure) async {
        let client = client(["": answer])
        await #expect(throws: failure) { _ = try await client.status(of: "owner/name") }
    }

    @Test(arguments: ["secret", "", nil] as [String?])
    func tokenIsOnlySentWhenThereIsOne(_ token: String?) async throws {
        let header = Mutex<String?>(nil)
        let client = GitHubClient(token: token) { request in
            header.withLock { $0 = request.value(forHTTPHeaderField: "Authorization") }
            #expect(request.url?.host() == "api.github.com")
            throw URLError(.notConnectedToInternet)
        }
        await #expect(throws: GitHubFailure.unreachable) { _ = try await client.status(of: "owner/name") }
        #expect(header.withLock { $0 } == (token == "secret" ? "Bearer secret" : nil))
    }

    @Test func updatesStayBelowTheHourlyLimit() {
        let anonymous = GitHubClient(token: nil), signedIn = GitHubClient(token: "secret")
        for count in 1...30 {
            #expect(Double(count * 5) * 3600 / anonymous.updateInterval(repositories: count) <= 60)
            #expect(signedIn.updateInterval(repositories: count) == 900)
        }
    }

    @Test(arguments: [
        "owner/my.repo", " owner/my.repo\n", "https://github.com/owner/my.repo", "github.com/owner/my.repo/issues/1",
        "https://github.com/owner/my.repo.git", "git@github.com:owner/my.repo.git",
    ])
    func repositoryIsReadFromAddresses(_ text: String) {
        #expect(GitHubClient.repository(from: text) == "owner/my.repo")
    }

    @Test(arguments: ["", "owner", "owner/", "https://example.com/owner/name", "owner/..", "a b/c", "owner/na?me"])
    func otherTextIsNoRepository(_ text: String) {
        #expect(GitHubClient.repository(from: text) == nil)
    }

    // MARK: Helpers

    fileprivate struct Answer: Sendable {
        let body: String, code: Int, headers: [String: String]

        init(_ body: String, code: Int = 200, headers: [String: String] = [:]) {
            (self.body, self.code, self.headers) = (body, code, headers)
        }
    }

    /// Answers by the part of the path behind the repository. Everything else is not found.
    private func client(_ answers: [String: Answer]) -> GitHubClient {
        GitHubClient(token: nil) { request in
            let path = request.url!.path().replacing("/repos/owner/name", with: "")
            let answer = answers[path] ?? Answer("{}", code: 404)
            return (Data(answer.body.utf8), HTTPURLResponse(
                url: request.url!, statusCode: answer.code, httpVersion: nil, headerFields: answer.headers
            )!)
        }
    }

    private func runs(_ runs: (Int, Int, String, String?)...) -> String { self.runs(runs) }

    private func runs(_ runs: [(Int, Int, String, String?)]) -> String {
        let items = runs.map { workflow, number, status, conclusion in
            """
            {"workflow_id":\(workflow),"run_number":\(number),"status":"\(status)",
            "conclusion":\(conclusion.map { "\"\($0)\"" } ?? "null")}
            """
        }
        return "{\"workflow_runs\":[\(items.joined(separator: ","))]}"
    }
}
