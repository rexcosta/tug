import Foundation
import GHWrapper
import Testing
@testable import GitHubFeature

private func person(_ login: String, isBot: Bool = false) -> JSON { ["__typename": isBot ? "Bot" : "User", "login": login] }
private func link(_ fragment: String) -> String { "https://github.com/your-org/app-ios/pull/12#\(fragment)" }

/// A PR with every kind of comment, in no order.
var sampleComments: JSON {
    [
        "comments": ["nodes": [
            ["author": person("alice"), "body": String(repeating: "a", count: 1500), "createdAt": "2026-12-02T10:14:00Z", "url": link("issuecomment-1")] as JSON,
            ["author": NSNull(), "body": "Gone", "createdAt": "2026-12-04T08:00:00Z", "url": link("issuecomment-2")],
        ]],
        "reviews": ["nodes": [
            ["author": person("octocat"), "state": "CHANGES_REQUESTED", "body": "Two small things, see below.", "submittedAt": "2026-12-03T09:00:00Z", "url": link("pullrequestreview-3")] as JSON,
            ["author": person("erin"), "state": "APPROVED", "body": "  ", "submittedAt": "2026-12-03T10:00:00Z", "url": link("pullrequestreview-4")],
            ["author": person("frank"), "state": "PENDING", "body": "Not sent", "submittedAt": NSNull(), "url": link("pullrequestreview-5")],
        ]],
        "reviewThreads": ["nodes": [
            ["isResolved": true, "isOutdated": false, "path": "Sources/App.swift", "line": 42, "originalLine": 40, "comments": ["nodes": [
                ["author": person("octocat"), "body": "This crashes when the list is empty.", "createdAt": "2026-12-03T09:00:30Z", "url": link("discussion_r6")] as JSON,
                ["author": person("quality-bot", isBot: true), "body": "Fixed in abc123", "createdAt": "2026-12-03T11:00:00Z", "url": link("discussion_r7")],
            ]]] as JSON,
            ["isResolved": false, "isOutdated": true, "path": "README.md", "line": NSNull(), "originalLine": 7, "comments": ["nodes": [
                ["author": person("alice"), "body": "Typo here", "createdAt": "2026-12-01T09:00:00Z", "url": link("discussion_r8")] as JSON,
            ]]],
        ]],
    ]
}

@Suite struct CommentReadTests {
    @Test func aPRsCommentsAreReadInFullOldestFirst() async throws {
        let github = FakeGitHub()
        github.prComments = sampleComments
        let comments = try await github.client.comments(of: pr(12, repo: "app-ios"))

        #expect(comments.map(\.url.fragment) == ["discussion_r8", "issuecomment-1", "pullrequestreview-3", "discussion_r6", "discussion_r7", "issuecomment-2"])
        #expect(comments[0].kind == .code(file: "README.md", line: 7, isResolved: false, isOutdated: true))
        #expect(comments[1].body.count == 1500)
        #expect(comments[2].kind == .review(.changesRequested))
        #expect(comments[3].kind == .code(file: "Sources/App.swift", line: 42, isResolved: true, isOutdated: false))
        #expect(comments[4].author == bot("quality-bot"))
        #expect(comments[5].author == .ghost)
        #expect(comments[5].kind == .conversation)
    }

    @Test func theQueryHasTheLimitsAndSendsTheNumberAsANumber() async throws {
        let github = FakeGitHub()
        _ = try await github.client.comments(of: pr(12, repo: "app-ios"))
        let call = try #require(github.calls(with: "pullRequest(number:").first)
        let number = try #require(call.firstIndex(of: "number=12"))
        #expect(call[number - 1] == "-F")
        let name = try #require(call.firstIndex(of: "name=app-ios"))
        #expect(call[name - 1] == "-f")
        let query = try #require(call.first { $0.hasPrefix("query=") })
        for limit in ["comments(last: 100)", "reviews(last: 50)", "reviewThreads(last: 100)", "comments(first: 50)"] {
            #expect(query.contains(limit))
        }
    }

    @Test func aFailedReadSaysWhy() async {
        let github = FakeGitHub()
        github.commentsFail = true
        await #expect(throws: GitHubError.failed("Something went wrong (HTTP 502)")) { try await github.client.comments(of: pr(12)) }
    }
}

@MainActor @Suite struct CommentsStoreTests {
    private let github = FakeGitHub()
    private var reads: Int { github.calls(with: "pullRequest(number:").count }

    @Test func commentsAreReadOnceForEachVersionOfThePR() async {
        github.prComments = sampleComments
        let store = CommentsStore(client: github.client)
        let first = pr(12, repo: "app-ios")
        #expect(store.state(of: first) == .loading)

        await store.load(first)
        await store.load(first)
        #expect(reads == 1)
        guard case .loaded(let comments) = store.state(of: first) else { Issue.record("not loaded"); return }
        #expect(comments.count == 6)

        await store.load(pr(12, repo: "app-ios", lastCommitAt: "2026-12-05T10:00:00Z"))
        #expect(reads == 2)
    }

    @Test func aFailedReadShowsWhyAndTryAgainReadsAgain() async {
        let store = CommentsStore(client: github.client)
        github.commentsFail = true
        await store.load(pr(12))
        #expect(store.state(of: pr(12)) == .failed("Something went wrong (HTTP 502)"))

        github.commentsFail = false
        await store.reload(pr(12))
        #expect(store.state(of: pr(12)) == .loaded([]))
    }

    /// SwiftUI cancels the task of the details when they go away. The read goes on, so the
    /// comments are there when the person comes back.
    @Test func aReadGoesOnWhenTheDetailsGoAway() async {
        github.beforeAnswer = { _ in try? await Task.sleep(for: .milliseconds(300)) }
        let store = CommentsStore(client: github.client)
        let task = Task { await store.load(pr(12)) }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        await task.value
        #expect(store.state(of: pr(12)) == .loaded([]))
        #expect(reads == 1)
    }

    /// When a refresh changes the PR during a read, SwiftUI cancels the task of the details and
    /// starts a new one at once.
    @Test func aLoadThatStartsWhileACancelledOneReadsStillEndsLoaded() async {
        github.beforeAnswer = { _ in try? await Task.sleep(for: .milliseconds(200)) }
        let store = CommentsStore(client: github.client)
        let changed = pr(12, lastCommitAt: "2026-12-05T10:00:00Z")

        let first = Task { await store.load(pr(12)) }
        try? await Task.sleep(for: .milliseconds(50))
        first.cancel()
        let second = Task { await store.load(changed) }
        await first.value
        await second.value

        #expect(store.state(of: changed) == .loaded([]))
        #expect(reads == 2)
    }

    @Test func freshCommentsAreReadEvenWhenLoaded() async throws {
        github.prComments = sampleComments
        let store = CommentsStore(client: github.client)
        await store.load(pr(12))
        #expect(try await store.fresh(pr(12)).count == 6)
        #expect(reads == 2)
    }
}
