import Foundation
import GHWrapper
@testable import GitHubFeature

typealias JSON = [String: Any]

/// Answers like `gh` on a machine whose GitHub holds `repos`, recording every command.
/// The answers have the shape of the real ones, taken from `gh` 2.103.
final class FakeGitHub: CommandRunner, @unchecked Sendable {
    enum Failure { case loggedOut, badToken, network, refused }

    private let lock = NSLock()
    private var recorded: [[String]] = []
    private var running = 0
    private var mostRunning = 0

    var viewer = "octocat"
    var organizations = ["your-org"]
    var repos: [(name: String, prs: [JSON])] = []
    var pageSize = 100
    var failure: Failure?
    var brokenRepos: Set<String> = []
    var commentFails = false
    var commentTimesOut = false
    /// The `pullRequest` node that the query for a PR's comments gets.
    var prComments: JSON = ["comments": ["nodes": [JSON]()], "reviews": ["nodes": [JSON]()], "reviewThreads": ["nodes": [JSON]()]]
    var commentsFail = false
    var slowRepos: Set<String> = []
    /// What the search for the widgets finds. GitHub sends null for a PR that the login may not see.
    var waiting: [Any] = []
    var mine: [Any] = []
    /// What `gh auth login --web` prints while it waits, from the source of `gh` 2.103.
    var loginLines = [
        "", "! First copy your one-time code: AB12-CD34",
        "Open this URL to continue in your web browser: https://github.com/login/device",
    ]
    /// The last line of a login that GitHub refuses; nil for one that works.
    var loginRefusal: String?
    /// Runs after the code shows, so a test can hold the login there.
    var beforeLoginEnds: (@Sendable () async throws -> Void)?
    /// Runs before each answer, so a test can hold or count commands.
    var beforeAnswer: (@Sendable ([String]) async -> Void)?

    var calls: [[String]] { lock.withLock { recorded } }
    var mostAtOnce: Int { lock.withLock { mostRunning } }
    var client: GitHubClient { GitHubClient(runner: self, locateGH: { "/bin/gh" }) }

    var comments: [[String]] { calls.filter { $0.dropFirst().starts(with: ["pr", "comment"]) } }

    func calls(with text: String) -> [[String]] { calls.filter { $0.contains { $0.contains(text) } } }

    func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, onErrorLine: @escaping @Sendable (String) -> Void
    ) async throws -> CommandResult {
        lock.withLock {
            recorded.append([executable] + arguments)
            running += 1
            mostRunning = max(mostRunning, running)
        }
        defer { lock.withLock { running -= 1 } }
        await beforeAnswer?(arguments)

        if arguments.starts(with: ["auth", "login"]) {
            loginLines.forEach(onErrorLine)
            try await beforeLoginEnds?()
            let lastLine = loginRefusal ?? "✓ Logged in as \(viewer)"
            if loginRefusal == nil { failure = nil }
            return CommandResult(exitCode: loginRefusal == nil ? 0 : 1, stderr: (loginLines + [lastLine, ""]).joined(separator: "\n"))
        }

        switch failure {
        case .loggedOut: return CommandResult(exitCode: 4, stderr: "To get started with GitHub CLI, please run:  gh auth login\n")
        case .badToken: return CommandResult(exitCode: 1, stderr: "gh: Bad credentials (HTTP 401)\n")
        case .network: return CommandResult(exitCode: 1, stderr: "\nerror connecting to api.github.com\ncheck your internet connection\n")
        case .refused: return CommandResult(exitCode: 1, stderr: "gh: Resource protected by organization SAML enforcement.\n")
        case nil: break
        }

        if arguments.starts(with: ["pr", "comment"]) {
            if commentTimesOut { throw CommandError.timedOut }
            return commentFails ? CommandResult(exitCode: 1, stderr: "GraphQL: Could not add comment\n") : CommandResult(exitCode: 0)
        }

        let query = value("query", arguments) ?? ""
        let start = Int(value("cursor", arguments) ?? "0")!

        let account: JSON = ["login": viewer, "organizations": ["nodes": organizations.map { ["login": $0] }]]

        if query.contains("search(") {
            let found = value("search", arguments)?.contains("author:@me") == true ? mine : waiting
            // GitHub sends only what the query asks for.
            return ok(["viewer": account, "search": ["nodes": found.map { pr in (pr as? JSON)?.filter { query.contains($0.key) } ?? pr }]])
        }

        if query.contains("{ viewer {") {
            return ok(["viewer": account])
        }

        if query.contains("repositories(") {
            let owner = value("owner", arguments) ?? ""
            let nodes = repos.map { ["name": $0.name, "url": "https://github.com/\(owner)/\($0.name)", "pullRequests": ["totalCount": $0.prs.count]] as JSON }
            return ok(["repositoryOwner": ["repositories": page(nodes, from: start)]])
        }

        if query.contains("pullRequest(number:") {
            if commentsFail { return CommandResult(exitCode: 1, stderr: "gh: Something went wrong (HTTP 502)\n") }
            return ok(["repository": ["pullRequest": prComments]])
        }

        if query.contains("repository(") {
            let name = value("name", arguments) ?? ""
            if slowRepos.contains(name) { throw CommandError.timedOut }
            if brokenRepos.contains(name) {
                return CommandResult(exitCode: 1, stderr: "gh: Something went wrong (HTTP 502)\n")
            }
            let prs = repos.first { $0.name == name }?.prs ?? []
            return ok(["repository": ["pullRequests": page(prs, from: start)]])
        }

        let owner = value("owner", arguments) ?? ""
        let known = ([viewer] + organizations + ["Some-Project"]).first { $0.lowercased() == owner.lowercased() }
        return ok(["repositoryOwner": known.map { ["login": $0] as Any } ?? NSNull()])
    }

    private func value(_ key: String, _ arguments: [String]) -> String? {
        arguments.first { $0.hasPrefix("\(key)=") }.map { String($0.dropFirst(key.count + 1)) }
    }

    private func page(_ nodes: [JSON], from start: Int) -> JSON {
        let end = min(start + pageSize, nodes.count)
        return ["pageInfo": ["hasNextPage": end < nodes.count, "endCursor": "\(end)"], "nodes": Array(nodes[start..<end])]
    }

    private func ok(_ data: JSON) -> CommandResult {
        CommandResult(exitCode: 0, stdout: try! JSONSerialization.data(withJSONObject: ["data": data]))
    }
}

/// One PR as GitHub's GraphQL returns it.
func prJSON(_ number: Int, _ over: JSON = [:]) -> JSON {
    let base: JSON = [
        "number": number, "title": "PR \(number)", "url": "https://github.com/your-org/app/pull/\(number)",
        "headRefName": "feature-\(number)", "baseRefName": "main",
        "isDraft": false, "createdAt": "2026-10-22T10:00:00Z", "reviewDecision": "REVIEW_REQUIRED",
        "author": ["__typename": "User", "login": "alice"], "comments": ["nodes": [JSON]()], "reviews": ["nodes": [JSON]()],
        "reviewRequests": ["nodes": [JSON]()],
        "commits": ["nodes": [["commit": ["committedDate": "2026-10-22T09:00:00Z", "statusCheckRollup": NSNull()] as JSON]]],
    ]
    return base.merging(over) { $1 }
}

/// One PR as the search for the widgets returns it.
func foundJSON(_ number: Int, in repository: String = "your-org/app", _ over: JSON = [:]) -> JSON {
    let names = repository.split(separator: "/").map(String.init)
    let base: JSON = [
        "number": number, "title": "PR \(number)", "url": "https://github.com/\(repository)/pull/\(number)", "isDraft": false,
        "createdAt": "2026-10-22T10:00:00Z", "headRefName": "feature-\(number)", "baseRefName": "main", "reviewDecision": NSNull(),
        "mergeable": "UNKNOWN", "mergeStateStatus": "UNKNOWN", "author": ["__typename": "User", "login": "alice"],
        "repository": ["name": names[1], "owner": ["login": names[0]]], "commits": checksJSON(nil),
    ]
    return base.merging(over) { $1 }
}

/// The checks of the last commit, all in one word.
func checksJSON(_ state: String?) -> JSON {
    ["nodes": [["commit": ["statusCheckRollup": state.map { ["state": $0] as Any } ?? NSNull()]]]]
}
