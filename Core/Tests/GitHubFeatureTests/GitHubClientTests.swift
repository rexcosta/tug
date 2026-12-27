import Foundation
import GHWrapper
import Testing
import TestSupport
@testable import GitHubFeature

private let now = at("2026-10-23T12:00:00Z")

/// Collects what a callback gets, from any thread.
private final class Received<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Value] = []

    var values: [Value] { lock.withLock { stored } }
    func add(_ value: Value) { lock.withLock { stored.append(value) } }
}

@Suite struct LoginTests {
    private let expected = LoginCode(code: "AB12-CD34", url: URL(string: "https://github.com/login/device")!)

    private func codes(from github: FakeGitHub) async throws -> [LoginCode] {
        let received = Received<LoginCode>()
        try await github.client.logIn { received.add($0) }
        return received.values
    }

    @Test func theLoginGoesThroughTheBrowserAndShowsItsCodeOnce() async throws {
        let github = FakeGitHub()
        #expect(try await codes(from: github) == [expected])
        #expect(github.calls == [["/bin/gh", "auth", "login", "--web"]])
    }

    @Test func theCodeIsFoundWhenGHAlsoCopiesIt() async throws {
        let github = FakeGitHub()
        github.loginLines[1] = "! One-time code (AB12-CD34) copied to clipboard"
        #expect(try await codes(from: github) == [expected])
    }

    @Test(arguments: ["http://github.com/login/device", "file:///Applications"])
    func anAddressThatIsNotSecureIsNotOffered(address: String) async throws {
        let github = FakeGitHub()
        github.loginLines[2] = "Open this URL to continue in your web browser: \(address)"
        #expect(try await codes(from: github) == [])
    }

    @Test func aRefusedLoginGivesTheReasonAndNotTheCode() async {
        let github = FakeGitHub()
        github.loginRefusal = "failed to authenticate via web browser: This 'device_code' has expired."
        await #expect(throws: GitHubError.failed("This 'device_code' has expired.")) { try await codes(from: github) }
    }

    @Test func aLoginWithoutTheNetworkSaysSo() async {
        let github = FakeGitHub()
        github.loginLines = [""]
        github.loginRefusal = "error connecting to github.com\ncheck your internet connection or https://githubstatus.com"
        await #expect(throws: GitHubError.failed("error connecting to github.com")) { try await codes(from: github) }
    }

    @Test func onlyAMacWithGHIsInstalled() {
        #expect(FakeGitHub().client.isInstalled)
        #expect(!GitHubClient(runner: FakeGitHub(), locateGH: { nil }).isInstalled)
    }
}

@Suite struct AccountTests {
    @Test func theAccountHasTheViewerAndTheirOrganizations() async throws {
        let github = FakeGitHub()
        #expect(try await github.client.account() == Account(viewer: "octocat", organizations: ["your-org"]))
    }

    @Test func aTypedNameGetsGitHubsSpellingAndAnUnknownNameIsNil() async throws {
        let github = FakeGitHub()
        #expect(try await github.client.canonicalLogin(of: "some-project") == "Some-Project")
        #expect(try await github.client.canonicalLogin(of: "nobody") == nil)
    }

    @Test(arguments: [
        (FakeGitHub.Failure.loggedOut, GitHubError.loggedOut), (.badToken, .loggedOut),
        (.network, .failed("error connecting to api.github.com")),
    ])
    func failuresSayWhatWentWrong(failure: FakeGitHub.Failure, expected: GitHubError) async {
        let github = FakeGitHub()
        github.failure = failure
        await #expect(throws: expected) { try await github.client.account() }
    }

    @Test func aMacWithoutGHIsItsOwnError() async {
        let client = GitHubClient(runner: FakeGitHub(), locateGH: { nil })
        await #expect(throws: GitHubError.ghMissing) { try await client.account() }
    }
}

@Suite struct SnapshotTests {
    private func load(_ github: FakeGitHub, previous: Snapshot? = nil) async throws -> Snapshot {
        try await github.client.snapshot(of: "your-org", viewer: me, now: now, previous: previous)
    }

    @Test func aPRIsReadWithItsPeopleReviewsAndChecks() async throws {
        let github = FakeGitHub()
        github.repos = [("app", [prJSON(7, [
            "isDraft": true, "reviewDecision": NSNull(),
            "comments": ["nodes": [["author": ["__typename": "Bot", "login": "quality-bot"], "body": "ok", "createdAt": "2026-10-22T11:00:00Z"] as JSON]],
            "reviews": ["nodes": [[
                "author": ["__typename": "User", "login": "erin"], "state": "CHANGES_REQUESTED", "body": "Two nits", "submittedAt": "2026-10-22T12:00:00Z",
                "comments": ["totalCount": 2, "nodes": [["author": NSNull(), "body": "nit", "createdAt": "2026-10-22T12:30:00Z"] as JSON]] as JSON,
            ] as JSON]],
            "reviewRequests": ["nodes": [
                ["requestedReviewer": ["__typename": "Team", "slug": "ios"]], ["requestedReviewer": ["__typename": "User", "login": "carol"]],
                ["requestedReviewer": ["__typename": "Mannequin", "login": "old"]], ["requestedReviewer": NSNull()],
            ] as [JSON]],
        ])])]
        let read = try #require(try await load(github).repositories.first?.prs.first)

        #expect(read.id == "your-org/app#7")
        #expect(read.isDraft)
        #expect(read.reviewDecision == nil)
        #expect(read.author == user("alice"))
        #expect(read.lastCommitAt == at("2026-10-22T09:00:00Z"))
        #expect(read.comments == [message(bot("quality-bot"), "ok", "2026-10-22T11:00:00Z")])
        #expect(read.reviews == [review(
            user("erin"), .changesRequested, body: "Two nits", at: "2026-10-22T12:00:00Z", lineComments: 2,
            lastLineComment: message(.ghost, "nit", "2026-10-22T12:30:00Z")
        )])
        #expect(read.reviewRequests == [.team(slug: "ios"), .user(user("carol"))])
    }

    @Test func aPRKnowsItsBranchAndTheBranchItMergesInto() async throws {
        let github = FakeGitHub()
        github.repos = [("app", [prJSON(7, ["headRefName": "fix/login", "baseRefName": "develop"])])]
        let read = try #require(try await load(github).repositories.first?.prs.first)
        #expect(read.branch == "fix/login")
        #expect(read.baseBranch == "develop")
        #expect(github.calls(with: "headRefName baseRefName").count == 1)
    }

    @Test(arguments: [
        (["__typename": "CheckRun", "name": "c", "status": "COMPLETED", "conclusion": "SUCCESS"], Check.Result.success),
        (["__typename": "CheckRun", "name": "c", "status": "COMPLETED", "conclusion": "SKIPPED"], .success),
        (["__typename": "CheckRun", "name": "c", "status": "COMPLETED", "conclusion": "NEUTRAL"], .success),
        (["__typename": "CheckRun", "name": "c", "status": "COMPLETED", "conclusion": "CANCELLED"], .failure),
        (["__typename": "CheckRun", "name": "c", "status": "IN_PROGRESS"], .pending),
        (["__typename": "StatusContext", "context": "c", "state": "SUCCESS"], .success),
        (["__typename": "StatusContext", "context": "c", "state": "EXPECTED"], .pending),
        (["__typename": "StatusContext", "context": "c", "state": "ERROR"], .failure),
    ])
    func everyKindOfCheckHasAResult(node: [String: String], result: Check.Result) async throws {
        let github = FakeGitHub()
        let rollup: JSON = ["contexts": ["nodes": [node]]]
        github.repos = [("app", [prJSON(1, [
            "commits": ["nodes": [["commit": ["committedDate": "2026-10-22T09:00:00Z", "statusCheckRollup": rollup] as JSON]]],
        ])])]
        #expect(try await load(github).repositories.first?.prs.first?.checks == [Check(name: "c", result: result)])
    }

    @Test func everyPageIsRead() async throws {
        let github = FakeGitHub()
        github.pageSize = 2
        github.repos = [("a", []), ("b", []), ("c", (1...5).map { prJSON($0) })]
        let snapshot = try await load(github)
        #expect(snapshot.repositories.map(\.name) == ["a", "b", "c"])
        #expect(snapshot.repositories.first?.url == URL(string: "https://github.com/your-org/a"))
        #expect(snapshot.repositories.last?.prs.map(\.number) == [1, 2, 3, 4, 5])
        #expect(snapshot.fetchedAt == now)
    }

    @Test func aRepositoryWithThousandsOfPRsIsReadOnlyUpToTheNewest100() async throws {
        let github = FakeGitHub()
        github.pageSize = 25
        github.repos = [("huge", (1...3000).map { prJSON($0) }), ("exact", (1...100).map { prJSON($0) })]
        let repositories = try await load(github).repositories
        #expect(repositories.map(\.prs.count) == [100, 100])
        #expect(repositories.map(\.hasUnreadPRs) == [true, false])
        #expect(github.calls(with: "name=huge").count == 4)
    }

    @Test func onlyRepositoriesWithOpenPRsAreAskedForPRs() async throws {
        let github = FakeGitHub()
        github.repos = [("app", [prJSON(1)]), ("website", [])]
        _ = try await load(github)
        #expect(github.calls(with: "name=").compactMap { $0.first { $0.hasPrefix("name=") } } == ["name=app"])
    }

    @Test func aBigOrganizationIsReadAFewRepositoriesAtATime() async throws {
        let github = FakeGitHub()
        github.repos = (1...30).map { ("repo-\($0)", [prJSON(1)]) }
        github.beforeAnswer = { _ in try? await Task.sleep(for: .milliseconds(5)) }
        #expect(try await load(github).repositories.map(\.name) == (1...30).map { "repo-\($0)" })
        #expect((2...6).contains(github.mostAtOnce))
    }

    @Test func oneBrokenRepositoryKeepsItsLastPRsAndDoesNotStopTheRest() async throws {
        let github = FakeGitHub()
        github.repos = [("app", [prJSON(1)]), ("website", [prJSON(2)])]
        let first = try await load(github)
        github.brokenRepos = ["app"]
        github.repos[1].prs.append(prJSON(3))
        let second = try await load(github, previous: first)
        try #require(second.repositories.count == 2)

        #expect(second.repositories[0].loadError == "Something went wrong (HTTP 502)")
        #expect(second.repositories[0].prs.map(\.number) == [1])
        #expect(second.repositories[1].loadError == nil)
        #expect(second.repositories[1].prs.map(\.number) == [2, 3])
    }

    @Test func aRepositoryThatTakesTooLongKeepsItsLastPRsToo() async throws {
        let github = FakeGitHub()
        github.repos = [("app", [prJSON(1)]), ("website", [prJSON(2)])]
        let first = try await load(github)
        github.slowRepos = ["app"]
        let second = try await load(github, previous: first)
        #expect(second.repositories.map(\.loadError) == ["GitHub took too long to answer", nil])
        #expect(second.repositories.first?.prs.map(\.number) == [1])
    }

    @Test func anExpiredLoginStopsTheWholeRefresh() async {
        let github = FakeGitHub()
        github.repos = [("app", [prJSON(1)])]
        github.beforeAnswer = { [unowned github] in if $0.contains("name=app") { github.failure = .badToken } }
        await #expect(throws: GitHubError.loggedOut) { try await load(github) }
    }
}

@Suite struct CommentTests {
    @Test func aCommentGoesToItsPR() async throws {
        let github = FakeGitHub()
        try await github.client.comment("Hello", on: pr(1831, repo: "app"))
        #expect(github.calls == [["/bin/gh", "pr", "comment", "1831", "--repo", "your-org/app", "--body", "Hello"]])
    }

    @Test func aRefusedCommentSaysWhy() async {
        let github = FakeGitHub()
        github.commentFails = true
        await #expect(throws: GitHubError.failed("GraphQL: Could not add comment")) { try await github.client.comment("Hello", on: pr()) }
    }
}
