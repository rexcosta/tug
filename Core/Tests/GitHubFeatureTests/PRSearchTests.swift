import Foundation
import GHWrapper
import Shared
import Testing
import TestSupport
@testable import GitHubFeature

/// Who was asked for a review.
private enum Reviewer {
    case me, carol, team, bot, deleted

    var json: Any {
        switch self {
        case .me: ["__typename": "User", "login": "octocat"]
        case .carol: ["__typename": "User", "login": "carol"]
        case .team: ["__typename": "Team"]
        case .bot: ["__typename": "Bot"]
        case .deleted: NSNull()
        }
    }
}

private func october(_ day: Int) -> String { "2026-10-\(day)T10:00:00Z" }

/// A PR of the 17th, and who was asked on which day after that.
private func asked(_ number: Int, _ requests: [(Reviewer, Int)]) -> JSON {
    let nodes = requests.map { ["createdAt": october($1), "requestedReviewer": $0.json] as JSON }
    return foundJSON(number, ["createdAt": october(17), "timelineItems": ["nodes": nodes]])
}

@MainActor @Suite struct PRSearchTests {
    private let github = FakeGitHub(), storage = MemoryStorage(), noon = at("2026-10-23T12:00:00Z")

    private func makeStore(client: GitHubClient? = nil) -> GitHubStore {
        GitHubStore(client: client ?? github.client, storage: storage, now: { [noon] in noon })
    }
    private func found() async throws -> FoundPRs {
        let store = makeStore()
        await store.search.refresh()
        return try #require(store.search.found)
    }

    // MARK: What it reads

    /// To read an account costs many times more, and it would have only the PRs of that one.
    @Test func itSearchesInAllOfGitHubForBothWidgets() async throws {
        (github.waiting, github.mine) = ([foundJSON(1)], [foundJSON(2, in: "octocat/dotfiles")])
        let found = try await found()
        #expect(found.waiting.map(\.id) == ["your-org/app#1"] && found.mine.map(\.id) == ["octocat/dotfiles#2"])
        #expect(found.account == Account(viewer: "octocat", organizations: ["your-org"]) && found.fetchedAt == noon)
        #expect(github.calls.count == 2)
        // The oldest first, because GitHub sends only 50, and those that have waited longest have to be among them.
        #expect(github.calls(with: "search=is:open is:pr archived:false draft:false review-requested:@me sort:created-asc").count == 1)
        #expect(github.calls(with: "search=is:open is:pr archived:false author:@me").count == 1)
    }

    @Test func aPRHasWhatARowAReminderAndAnActionNeed() async throws {
        github.waiting = [foundJSON(7, ["title": "Fix the login", "headRefName": "fix/login", "baseRefName": "develop"])]
        let read = try #require(try await found().waiting.first?.pr), url = URL(string: "https://github.com/your-org/app/pull/7")!
        #expect(read.author == user("alice") && read.createdAt == at("2026-10-22T10:00:00Z") && read.url == url)
        #expect(ReminderSubject(read) == ReminderSubject(owner: "your-org", repo: "app", number: 7, title: "Fix the login", url: url))
        let target = ActionTarget.branch(read, comments: CommentsStore(client: github.client)), values = try await target.values([])
        #expect(target.folder == .repository(owner: "your-org", name: "app", url: URL(string: "https://github.com/your-org/app")!))
        #expect(values[.branch] == "fix/login" && values[.baseBranch] == "develop")
    }

    @Test func aPRThatTheLoginMayNotSeeAndADeletedAccountHideNothing() async throws {
        github.waiting = [NSNull(), foundJSON(1, ["author": NSNull()])]
        github.mine = [foundJSON(2), NSNull()]
        let found = try await found()
        #expect(found.waiting.map(\.pr.author) == [.ghost] && found.mine.map(\.pr.number) == [2])
    }

    // MARK: How long it waits

    @Test(arguments: [
        // The newest request of me, whoever else was asked after that.
        ([(.me, 20), (.me, 21), (.team, 22), (.carol, 23)], 21),
        // Else of a team.
        ([(.team, 18), (.team, 19), (.carol, 20), (.deleted, 21)], 19),
        // Else since it was opened.
        ([(.carol, 20), (.bot, 20), (.deleted, 21)], 17), ([], 17),
    ] as [([(Reviewer, Int)], Int)])
    private func itWaitsSinceTheNewestRequest(requests: [(Reviewer, Int)], day: Int) async throws {
        github.waiting = [asked(1, requests)]
        #expect(try await found().waiting.map(\.waitingSince) == [at(october(day))])
    }

    @Test func theOneThatHasWaitedLongestComesFirst() async throws {
        github.waiting = [asked(1, [(.me, 21)]), asked(2, [(.me, 18)]), asked(3, [(.me, 18), (.me, 22)]), asked(4, [(.team, 19)])]
        #expect(try await found().waiting.map(\.pr.number) == [2, 4, 1, 3])
    }

    // MARK: What my own need

    /// At first all of them are true. Each step takes the first one away, and then the next one shows.
    @Test func theFirstStatusThatIsTrueCounts() async throws {
        var node = foundJSON(1, [
            "isDraft": true, "mergeable": "CONFLICTING", "commits": checksJSON("FAILURE"), "reviewDecision": "CHANGES_REQUESTED",
            "mergeStateStatus": "CLEAN",
        ])
        func status() async throws -> PRStatus? {
            github.mine = [node]
            return try #require(try await found().mine.first).status
        }
        #expect(try await status() == .draft)
        node["isDraft"] = false
        #expect(try await status() == .conflicts)
        node["mergeable"] = "MERGEABLE"
        #expect(try await status() == .checksFailed)
        node["commits"] = checksJSON("ERROR")
        #expect(try await status() == .checksFailed)
        node["commits"] = checksJSON("PENDING")
        #expect(try await status() == .changesRequested)
        node["reviewDecision"] = "REVIEW_REQUIRED"
        #expect(try await status() == .readyToMerge)
        node["mergeStateStatus"] = "HAS_HOOKS"
        #expect(try await status() == .readyToMerge)
        node["mergeStateStatus"] = "BLOCKED"
        #expect(try await status() == .checksRunning)
        node["commits"] = checksJSON("EXPECTED")
        #expect(try await status() == .checksRunning)
        node["commits"] = checksJSON("SUCCESS")
        #expect(try await status() == .reviewRequired)
        node["reviewDecision"] = "APPROVED"
        #expect(try await status() == .approved)
        // GitHub says neither that it needs a review nor that it can be merged.
        node["reviewDecision"] = NSNull()
        #expect(try await status() == nil)
    }

    /// GitHub needs a moment to find out whether a PR can be merged.
    @Test func whatGitHubDoesNotKnowYetIsNoStatus() async throws {
        github.mine = [
            foundJSON(1, ["mergeable": "UNKNOWN", "mergeStateStatus": "UNKNOWN", "commits": checksJSON("SUCCESS")]),
            foundJSON(2, ["mergeable": "UNKNOWN", "mergeStateStatus": "UNKNOWN", "reviewDecision": "APPROVED", "commits": checksJSON(nil)]),
        ]
        #expect(try await found().mine.map(\.status) == [nil, .approved])
    }

    @Test func whatNeedsMeComesFirstAndDraftsComeLast() async throws {
        let some: [(status: JSON, day: Int)] = [
            (["isDraft": true], 22), (["reviewDecision": "REVIEW_REQUIRED"], 21), (["mergeable": "CONFLICTING"], 11),
            ([:], 20), (["commits": checksJSON("FAILURE")], 14), (["reviewDecision": "APPROVED"], 19), (["isDraft": true], 23),
            (["reviewDecision": "CHANGES_REQUESTED"], 13), (["commits": checksJSON("PENDING")], 18), (["mergeStateStatus": "CLEAN"], 12),
        ]
        github.mine = some.map { foundJSON($0.day, ["createdAt": october($0.day)].merging($0.status) { $1 }) }
        let mine = try await found().mine
        #expect(mine.map(\.pr.number) == [14, 13, 12, 11, 21, 20, 19, 18, 23, 22])
        #expect(mine.map(\.status) == [
            .checksFailed, .changesRequested, .readyToMerge, .conflicts, .reviewRequired, nil, .approved, .checksRunning, .draft, .draft,
        ])
    }

    // MARK: When it reads

    /// The dashboard refreshes both widgets at the same moment.
    @Test func aSecondCallJoinsTheSearchThatGoesOn() async {
        let store = makeStore(), gate = Gate()
        github.beforeAnswer = { _ in await gate.pass() }
        let first = Task { await store.search.refresh() }
        await gate.waitForArrival()
        var isSecondDone = false
        let second = Task { await store.search.refresh(); isSecondDone = true }
        // A search asks for both lists at once.
        await until { github.calls.count == 2 }
        for _ in 0..<100 { await Task.yield() }
        #expect(!isSecondDone && github.calls.count == 2)
        await gate.open()
        await first.value
        await second.value
        #expect(github.calls.count == 2 && store.search.found != nil)
        await store.search.refresh()
        #expect(github.calls.count == 4)
    }

    @Test func aFailedSearchKeepsWhatAnEarlierOneFound() async {
        github.mine = [foundJSON(1)]
        let store = makeStore()
        await store.search.refresh()
        github.failure = .network
        await store.search.refresh()
        #expect(store.search.found?.mine.count == 1 && !store.search.needsSetup)
        #expect(store.search.problem == "Can’t read GitHub: error connecting to api.github.com.")
        github.failure = nil
        await store.search.refresh()
        #expect(store.search.problem == nil)
    }

    /// The card shows it before "Last good refresh 10:42."
    @Test func aProblemIsAWholeSentence() async {
        github.failure = .refused
        let store = makeStore()
        await store.search.refresh()
        #expect(store.search.problem == "Can’t read GitHub: Resource protected by organization SAML enforcement.")
    }

    /// Another login has other PRs. So without a connection after that, nobody knows what waits.
    @Test func withoutALoginNothingStays() async {
        github.mine = [foundJSON(1)]
        let store = makeStore()
        await store.search.refresh()
        github.failure = .loggedOut
        await store.search.refresh()
        #expect(store.search.needsSetup && store.search.found == nil && store.search.problem == nil)
        github.failure = .network
        await store.search.refresh()
        #expect(!store.search.needsSetup && store.search.found == nil && store.search.problem != nil)
        github.failure = nil
        await store.search.refresh()
        #expect(store.search.found?.mine.count == 1 && store.search.problem == nil)
    }

    @Test func aMacWithoutGHNeedsASetup() async {
        let store = makeStore(client: GitHubClient(runner: github, locateGH: { nil }))
        await store.search.refresh()
        #expect(store.search.needsSetup && store.search.problem == nil && github.calls.isEmpty)
    }

    // MARK: The window

    /// Else the window says "Reading GitHub…" while nothing reads.
    @Test func aSearchLeavesTheSetupOfTheWindowAlone() async {
        github.failure = .loggedOut
        let store = makeStore()
        await store.refresh()
        #expect(store.setupProblem == .loggedOut)
        github.failure = nil
        await store.search.refresh()
        #expect(store.search.found != nil && store.setupProblem == .loggedOut)
        await store.refresh()
        github.failure = .loggedOut
        await store.search.refresh()
        #expect(store.search.needsSetup && store.setupProblem == nil && storage.files.isEmpty)
    }
}
