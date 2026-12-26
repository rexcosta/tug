import Foundation
import Testing
@testable import DashboardCore

/// Holds the commands that reach it until the test opens it. It gives up after a few
/// seconds, so that code which waits when it should not fails its test instead of hanging.
actor Gate {
    private var isOpen = false
    private(set) var arrivals = 0

    func pass() async {
        arrivals += 1
        await wait { isOpen }
    }

    func open() { isOpen = true }

    func waitForArrival() async {
        await wait { arrivals > 0 }
    }

    private func wait(until isDone: () -> Bool) async {
        let deadline = ContinuousClock.now + patience
        while !isDone(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(1)) }
    }
}

/// Settings that last as long as the test, and leave no file in ~/Library/Preferences.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    override func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
}

/// A Mac on which a test can install `gh`.
private final class Disk: @unchecked Sendable {
    var hasGH = false
}

private func idlePR(_ number: Int, _ over: JSON = [:]) -> JSON {
    prJSON(number, [
        "createdAt": "2026-10-19T10:00:00Z", "author": ["__typename": "User", "login": "frank"],
        "commits": ["nodes": [JSON]()],
        "reviewRequests": ["nodes": [["requestedReviewer": ["__typename": "User", "login": "carol"]]]],
    ].merging(over) { $1 })
}

private var mine: JSON { ["author": ["__typename": "User", "login": "octocat"]] }

@MainActor
@Suite(.timeLimit(.minutes(1))) struct DashboardStoreTests {
    private let github = FakeGitHub()
    private let defaults = MemoryDefaults()
    private final class Clock { var now = at("2026-10-23T12:00:00Z") }
    private let clock = Clock()

    init() {
        github.repos = [("app", [prJSON(1), prJSON(2, mine)]), ("beta", [prJSON(3)]), ("website", [])]
    }

    private func makeStore() -> DashboardStore {
        DashboardStore(client: github.client, defaults: defaults, now: { [clock] in clock.now })
    }

    private func loadedStore() async -> DashboardStore {
        let store = makeStore()
        await store.refresh()
        return store
    }

    // MARK: Accounts

    @Test func theFirstStartShowsAnOrganizationAndListsThePersonalAccount() async {
        let store = await loadedStore()
        #expect(store.owners == ["octocat", "your-org"])
        #expect(store.selectedOwner == "your-org")
        #expect(store.snapshot?.repositories.map(\.name) == ["app", "beta", "website"])
    }

    @Test func withoutOrganizationsThePersonalAccountShows() async {
        github.organizations = []
        #expect(await loadedStore().selectedOwner == "octocat")
    }

    @Test func theSelectedAccountComesBackAtTheNextStart() async {
        let store = await loadedStore()
        store.select(owner: "octocat")
        #expect(await loadedStore().selectedOwner == "octocat")
    }

    @Test func anAddedAccountIsSelectedAndComesBackAtTheNextStart() async {
        let store = await loadedStore()
        #expect(await store.addOwner(" @some-project ") == nil)
        #expect(store.selectedOwner == "Some-Project")
        #expect(await loadedStore().owners == ["octocat", "your-org", "Some-Project"])
    }

    @Test func anAccountIsAddedBeforeItsRepositoriesAreRead() async {
        let store = await loadedStore()
        let gate = Gate()
        github.beforeAnswer = { if $0.contains(where: { $0.contains("{ viewer {") }) { await gate.pass() } }
        #expect(await store.addOwner("some-project") == nil)
        #expect(store.selectedOwner == "Some-Project")
        #expect(store.isRefreshing)
        await gate.open()
        await store.refresh()
        #expect(store.snapshot?.owner == "Some-Project")
    }

    @Test func anUnknownAccountIsNotAdded() async {
        let store = await loadedStore()
        #expect(await store.addOwner("nobody") == "GitHub has no account named nobody")
        #expect(store.owners == ["octocat", "your-org"])
        #expect(store.selectedOwner == "your-org")
    }

    @Test func addingAListedAccountOnlySelectsIt() async {
        let store = await loadedStore()
        #expect(await store.addOwner("OCTOCAT") == nil)
        #expect(store.selectedOwner == "octocat")
        #expect(store.owners == ["octocat", "your-org"])
    }

    @Test func removingTheSelectedAccountGoesBackToTheDefault() async {
        let store = await loadedStore()
        _ = await store.addOwner("some-project")
        store.removeOwner("Some-Project")
        #expect(store.owners == ["octocat", "your-org"])
        #expect(store.selectedOwner == "your-org")
    }

    // MARK: Refresh

    @Test func aFailedRefreshKeepsTheDataAndShowsTheError() async {
        let store = await loadedStore()
        github.failure = .network
        await store.refresh()
        #expect(store.refreshError == "error connecting to api.github.com")
        #expect(store.snapshot?.repositories.count == 3)
        github.failure = nil
        await store.refresh()
        #expect(store.refreshError == nil)
    }

    @Test func aLoginProblemShowsUntilItIsFixed() async {
        github.failure = .loggedOut
        let store = await loadedStore()
        #expect(store.setupProblem == .loggedOut)
        #expect(store.refreshError == nil)
        github.failure = nil
        await store.refresh()
        #expect(store.setupProblem == nil)
        #expect(store.snapshot != nil)
    }

    @Test func aMissingGHIsASetupProblem() async {
        let store = DashboardStore(client: GitHubClient(runner: github, locateGH: { nil }), defaults: defaults)
        await store.refresh()
        #expect(store.setupProblem == .ghMissing)
    }

    // MARK: Setup

    private func wait(until isDone: () -> Bool) async {
        let deadline = ContinuousClock.now + patience
        while !isDone(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(1)) }
    }

    private let code = LoginCode(code: "AB12-CD34", url: URL(string: "https://github.com/login/device")!)

    /// A store that shows its login code and waits for the person to type it on GitHub.
    private func storeWaitingForLogin(_ gate: Gate) async -> (DashboardStore, Task<Void, Never>) {
        github.failure = .loggedOut
        github.beforeLoginEnds = {
            await gate.pass()
            try Task.checkCancellation()
        }
        let store = await loadedStore()
        let login = Task { await store.logIn() }
        await wait { store.loginState == .waiting(code) }
        #expect(store.loginState == .waiting(code))
        return (store, login)
    }

    @Test func aMacWithoutGHSaysSoBeforeAnythingIsRead() {
        let store = DashboardStore(client: GitHubClient(runner: github, locateGH: { nil }), defaults: defaults)
        #expect(store.setupProblem == .ghMissing)
        #expect(makeStore().setupProblem == nil)
        #expect(github.calls.isEmpty)
    }

    @Test func comingBackToTheAppFindsAGHInstalledMeanwhile() async {
        let disk = Disk()
        let client = GitHubClient(runner: github, locateGH: { disk.hasGH ? "/bin/gh" : nil })
        let store = DashboardStore(client: client, defaults: defaults)
        await store.recheckSetup()
        #expect(store.setupProblem == .ghMissing)
        disk.hasGH = true
        await store.recheckSetup()
        #expect(store.setupProblem == nil)
        #expect(store.snapshot != nil)
    }

    @Test func comingBackToAWorkingAppReadsNothing() async {
        let store = await loadedStore()
        let count = github.calls.count
        await store.recheckSetup()
        #expect(github.calls.count == count)
    }

    @Test func comingBackFromTheBrowserLeavesTheLoginAlone() async {
        let gate = Gate()
        let (store, login) = await storeWaitingForLogin(gate)
        let count = github.calls.count
        await store.recheckSetup()
        #expect(github.calls.count == count)
        #expect(store.loginState == .waiting(code))
        await gate.open()
        await login.value
    }

    @Test func aLoginShowsItsCodeAndThenTheDashboard() async {
        let gate = Gate()
        let (store, login) = await storeWaitingForLogin(gate)
        #expect(store.setupProblem == .loggedOut)
        await gate.open()
        await login.value
        #expect(store.loginState == .idle)
        #expect(store.loginError == nil)
        #expect(store.setupProblem == nil)
        #expect(store.snapshot != nil)
    }

    @Test func aSecondClickDoesNotStartASecondLogin() async {
        let gate = Gate()
        let (store, login) = await storeWaitingForLogin(gate)
        await store.logIn()
        #expect(store.loginState == .waiting(code))
        await gate.open()
        await login.value
        #expect(github.calls(with: "login").filter { $0.contains("auth") }.count == 1)
    }

    @Test func aRefusedLoginSaysWhyAndCanBeTriedAgain() async {
        github.failure = .loggedOut
        github.loginRefusal = "failed to authenticate via web browser: access denied"
        let store = await loadedStore()
        await store.logIn()
        #expect(store.loginError == "access denied")
        #expect(store.loginState == .idle)
        #expect(store.setupProblem == .loggedOut)
        github.loginRefusal = nil
        await store.logIn()
        #expect(store.loginError == nil)
        #expect(store.setupProblem == nil)
    }

    @Test func aCancelledLoginGoesBackToTheButtonWithoutAnError() async {
        let gate = Gate()
        let (store, login) = await storeWaitingForLogin(gate)
        store.cancelLogin()
        #expect(store.loginState == .idle)
        await gate.open()
        await login.value
        #expect(store.loginState == .idle)
        #expect(store.loginError == nil)
        #expect(store.setupProblem == .loggedOut)
    }

    @Test func aLoginIsNotHiddenByARefreshThatStartedBeforeIt() async {
        let loginGate = Gate(), refreshGate = Gate()
        let (store, login) = await storeWaitingForLogin(loginGate)
        github.beforeAnswer = { [unowned github] _ in
            guard github.failure != nil else { return }
            await refreshGate.pass()
            github.failure = .loggedOut
        }
        let old = Task { await store.refresh() }
        await refreshGate.waitForArrival()
        await loginGate.open()
        await login.value
        #expect(store.setupProblem == nil)
        await refreshGate.open()
        await old.value
        #expect(store.setupProblem == nil)
    }

    @Test func aLoginInTerminalMeanwhileEndsTheOneInTheApp() async {
        let gate = Gate()
        let (store, login) = await storeWaitingForLogin(gate)
        github.failure = nil
        await store.refresh()
        #expect(store.setupProblem == nil)
        #expect(store.loginState == .idle)
        await gate.open()
        await login.value
        #expect(store.loginError == nil)
    }

    // MARK: Refreshing

    @Test func twoRefreshesAtOnceReadGitHubOnce() async {
        let gate = Gate()
        github.beforeAnswer = { _ in await gate.pass() }
        let store = makeStore()
        let first = Task { await store.refresh() }
        await gate.waitForArrival()
        #expect(store.isRefreshing)
        let second = Task { await store.refresh() }
        await Task.yield()
        await gate.open()
        await first.value
        await second.value
        #expect(github.calls(with: "{ viewer {").count == 1)
        #expect(!store.isRefreshing)
    }

    @Test func switchingAccountsDropsTheRefreshOfTheOldOne() async {
        let store = await loadedStore()
        let gate = Gate()
        github.beforeAnswer = { if $0.contains("owner=your-org") { await gate.pass() } }
        let old = Task { await store.refresh() }
        await gate.waitForArrival()
        github.repos = [("dotfiles", [])]
        store.select(owner: "octocat")
        await store.refresh()
        #expect(store.snapshot?.repositories.map(\.name) == ["dotfiles"])
        await gate.open()
        await old.value
        #expect(store.selectedOwner == "octocat")
        #expect(store.snapshot?.repositories.map(\.name) == ["dotfiles"])
        #expect(store.refreshError == nil)
        #expect(!store.isRefreshing)
    }

    @Test func theDataRefreshesAgainAndAgainUntilTheWindowCloses() async throws {
        let store = makeStore()
        let window = Task { await store.keepFresh(every: .milliseconds(5)) }
        while github.calls(with: "{ viewer {").count < 3 { try await Task.sleep(for: .milliseconds(2)) }
        window.cancel()
        await window.value
        let count = github.calls(with: "{ viewer {").count
        try await Task.sleep(for: .milliseconds(40))
        #expect(github.calls(with: "{ viewer {").count == count)
    }

    // MARK: Selection

    @Test func theFirstRepositoryAndItsFirstPRAreSelectedAtTheStart() async {
        let store = await loadedStore()
        #expect(store.selectedRepository?.name == "app")
        #expect(store.selectedPR?.number == 2)
    }

    @Test func anotherRepositorySelectsItsFirstPR() async {
        let store = await loadedStore()
        store.selectedRepositoryID = "beta"
        #expect(store.selectedPR?.number == 3)
        store.selectedRepositoryID = "website"
        #expect(store.selectedPR == nil)
    }

    @Test func aRefreshKeepsTheSelectionWhileItExists() async {
        let store = await loadedStore()
        store.selectedPRID = "your-org/app#1"
        await store.refresh()
        #expect(store.selectedPR?.number == 1)
        github.repos[0].prs.removeFirst()
        await store.refresh()
        #expect(store.selectedPR?.number == 2)
        github.repos.removeFirst()
        await store.refresh()
        #expect(store.selectedRepository?.name == "beta")
        #expect(store.selectedPR?.number == 3)
    }

    // MARK: Opening a reminder

    private func subject(_ number: Int?, repo name: String = "beta", owner: String = "your-org") -> ReminderSubject {
        var subject = ReminderSubject(pr(number ?? 0, repo: name))
        subject.owner = owner
        subject.number = number
        return subject
    }

    @Test func aReminderOpensItsPR() async {
        let store = await loadedStore()
        #expect(store.selectedPRID == "your-org/app#2")
        store.show(subject(3))
        #expect(store.selectedRepositoryID == "beta")
        #expect(store.selectedPRID == "your-org/beta#3")
        #expect(store.notFound == nil)
    }

    @Test func aReminderForARepositoryOpensIt() async {
        let store = await loadedStore()
        store.show(subject(nil, repo: "website"))
        #expect(store.selectedRepositoryID == "website")
        #expect(store.notFound == nil)
    }

    @Test func aReminderThatStartsTheAppOpensItsPROnceItIsRead() async {
        let store = makeStore()
        store.show(subject(3, owner: "octocat"))
        await store.refresh()
        #expect(store.selectedOwner == "octocat")
        #expect(store.selectedRepositoryID == "beta")
        #expect(store.selectedPR?.number == 3)
        #expect(store.notFound == nil)
    }

    @Test func aReminderOfAnotherAccountSwitchesToIt() async {
        let store = await loadedStore()
        store.show(subject(3, owner: "octocat"))
        #expect(store.selectedOwner == "octocat")
        await store.refresh()
        #expect(store.selectedPR?.number == 3)
        #expect(store.notFound == nil)
    }

    @Test func aPRThatIsNewerThanTheDataIsReadFirst() async {
        let store = await loadedStore()
        github.repos[1].prs.append(prJSON(4))
        store.show(subject(4))
        #expect(store.notFound == nil)
        await store.refresh()
        #expect(store.selectedPR?.number == 4)
        #expect(store.notFound == nil)
    }

    @Test func aPRThatIsNoLongerOpenSaysSoOnce() async {
        let store = await loadedStore()
        store.show(subject(99))
        await store.refresh()
        #expect(store.notFound == subject(99))
        store.notFound = nil
        await store.refresh()
        #expect(store.notFound == nil)
    }

    @Test func aReminderOfAnAccountThatIsGoneSaysSoAndKeepsTheAccount() async {
        let store = await loadedStore()
        store.show(subject(3, owner: "left-org"))
        await store.refresh()
        #expect(store.selectedOwner == "your-org")
        #expect(store.notFound == subject(3, owner: "left-org"))
    }

    @Test func aFailedReadDoesNotSayThatThePRIsGone() async {
        let store = await loadedStore()
        github.failure = .network
        store.show(subject(99))
        await store.refresh()
        #expect(store.notFound == nil)
    }

    // MARK: Pins

    @Test func aPinMovesARepositoryAndComesBackAtTheNextStart() async throws {
        let store = await loadedStore()
        let website = try #require(store.snapshot?.repositories.last)
        store.togglePin(website)
        #expect(store.sections?.pinned.map(\.name) == ["website"])
        #expect(store.isPinned(website))
        let next = await loadedStore()
        #expect(next.sections?.pinned.map(\.name) == ["website"])
        next.togglePin(website)
        #expect(next.sections?.pinned.isEmpty == true)
    }

    @Test func eachAccountHasItsOwnPins() async throws {
        let store = await loadedStore()
        store.togglePin(try #require(store.snapshot?.repositories.first))
        store.select(owner: "octocat")
        await store.refresh()
        #expect(store.sections?.pinned.isEmpty == true)
        store.select(owner: "your-org")
        await store.refresh()
        #expect(store.sections?.pinned.map(\.name) == ["app"])
    }

    // MARK: Ping

    private func storeWithIdlePR() async throws -> (DashboardStore, PullRequest) {
        github.repos = [("app", [idlePR(1831)])]
        let store = await loadedStore()
        return (store, try #require(store.selectedPR))
    }

    @Test func aPingPostsTheReminderOnce() async throws {
        let (store, pr) = try await storeWithIdlePR()
        #expect(store.pingState(of: pr) == .available)
        await store.ping(pr)
        await store.ping(pr)
        #expect(store.pingState(of: pr) == .pinged(at: clock.now, isSure: true))
        #expect(github.comments.map { $0.last } == ["Just a quick reminder about this PR, @carol."])
    }

    @Test func aSecondPingWhileTheFirstIsSentPostsNothing() async throws {
        let (store, pr) = try await storeWithIdlePR()
        let gate = Gate()
        github.beforeAnswer = { _ in await gate.pass() }
        let first = Task { await store.ping(pr) }
        await gate.waitForArrival()
        #expect(store.pingState(of: pr) == .sending)
        await store.ping(pr)
        await gate.open()
        await first.value
        #expect(github.comments.count == 1)
    }

    @Test func aFailedPingSaysWhyAndCanBeTriedAgain() async throws {
        let (store, pr) = try await storeWithIdlePR()
        github.commentFails = true
        await store.ping(pr)
        #expect(store.pingErrors[pr.id] == "GraphQL: Could not add comment")
        #expect(store.pingState(of: pr) == .available)
        github.commentFails = false
        await store.ping(pr)
        #expect(store.pingErrors[pr.id] == nil)
        #expect(store.pingState(of: pr) == .pinged(at: clock.now, isSure: true))
    }

    @Test func aPRThatCannotBePingedPostsNothing() async throws {
        let store = await loadedStore()
        let fresh = try #require(store.selectedPR)
        #expect(store.pingState(of: fresh) == .unavailable)
        await store.ping(fresh)
        #expect(github.comments.isEmpty)
    }

    private let pingedAt = at("2026-10-23T12:00:00Z")

    @Test func anotherPingIsPossibleOnlyAfterTwoDays() async throws {
        let (store, pr) = try await storeWithIdlePR()
        await store.ping(pr)
        let comment: JSON = ["author": ["__typename": "User", "login": "octocat"], "body": "Just a quick reminder", "createdAt": "2026-10-23T12:00:00Z"]
        github.repos = [("app", [idlePR(1831, ["comments": ["nodes": [comment]]])])]

        clock.now = at("2026-10-25T12:00:00Z")
        await store.refresh()
        #expect(store.pingState(of: try #require(store.selectedPR)) == .pinged(at: pingedAt, isSure: true))
        await store.ping(try #require(store.selectedPR))
        #expect(github.comments.count == 1)

        clock.now = at("2026-10-25T12:00:01Z")
        await store.refresh()
        #expect(store.pingState(of: try #require(store.selectedPR)) == .available)
        await store.ping(try #require(store.selectedPR))
        #expect(github.comments.count == 2)
    }

    @Test func aPingIsRememberedAtTheNextStart() async throws {
        let (store, pr) = try await storeWithIdlePR()
        await store.ping(pr)
        let next = await loadedStore()
        #expect(next.pingState(of: pr) == .pinged(at: pingedAt, isSure: true))
        await next.ping(pr)
        #expect(github.comments.count == 1)
    }

    @Test func aPingWithoutAnAnswerCountsBecauseItMayHaveArrived() async throws {
        let (store, pr) = try await storeWithIdlePR()
        github.commentTimesOut = true
        await store.ping(pr)
        #expect(store.pingState(of: pr) == .pinged(at: pingedAt, isSure: false))
        #expect(store.pingErrors[pr.id] == nil)

        github.commentTimesOut = false
        await store.refresh()
        await store.ping(pr)
        let next = await loadedStore()
        #expect(next.pingState(of: pr) == .pinged(at: pingedAt, isSure: false))
        #expect(github.comments.count == 1)

        clock.now = at("2026-10-25T12:00:01Z")
        await next.refresh()
        #expect(next.pingState(of: pr) == .available)
    }

    @Test func aPingThatTheEndOfTheAppInterruptsCountsToo() async throws {
        let (store, pr) = try await storeWithIdlePR()
        let gate = Gate()
        github.beforeAnswer = { if $0.starts(with: ["pr", "comment"]) { await gate.pass() } }
        let sending = Task { await store.ping(pr) }
        await gate.waitForArrival()
        let next = await loadedStore()
        #expect(next.pingState(of: pr) == .pinged(at: pingedAt, isSure: false))
        await gate.open()
        await sending.value
        #expect(store.pingState(of: pr) == .pinged(at: pingedAt, isSure: true))
    }

    @Test func aRefusedPingIsNotRemembered() async throws {
        let (store, pr) = try await storeWithIdlePR()
        github.commentFails = true
        await store.ping(pr)
        #expect(await loadedStore().pingState(of: pr) == .available)
    }
}

/// Reads a real account through the installed `gh`: LIVE_OWNER=cli swift test --filter LiveTests
@Suite struct LiveTests {
    static let owner = ProcessInfo.processInfo.environment["LIVE_OWNER"]

    @Test(.enabled(if: owner != nil)) func gitHubAcceptsTheQueries() async throws {
        let viewer = try await GitHubClient.live.account().viewer
        let snapshot = try await GitHubClient.live.snapshot(of: Self.owner!, viewer: viewer, now: .now, previous: nil)
        #expect(!snapshot.repositories.isEmpty)
        for repository in snapshot.repositories {
            #expect(repository.loadError == nil)
            #expect(repository.prs.count == min(repository.openPRCount, 100))
        }
        print("live:", snapshot.repositories.map { "\($0.name) \($0.prs.count)" }.joined(separator: ", "))
    }
}
