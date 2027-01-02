import GHWrapper
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import GitHubFeature

/// What both widgets do the same, each test does with both.
private enum Kind: CaseIterable { case waiting, mine }

@MainActor @Suite(.timeLimit(.minutes(1))) struct PRWidgetTests {
    private final class Clock { var now = at("2026-10-23T12:00:00Z") }
    private final class Opened { var windows: [String] = [], pages: [URL] = [] }
    private let github = FakeGitHub(), app = FakeApp(), clock = Clock(), opened = Opened()

    init() { github.repos = [("app", [prJSON(1), prJSON(2)]), ("beta", [prJSON(3)])] }

    private func makeStore(client: GitHubClient? = nil, storage: MemoryStorage = MemoryStorage()) -> GitHubStore {
        GitHubStore(client: client ?? github.client, storage: storage, now: { [clock] in clock.now })
    }
    private func waiting(_ store: GitHubStore) -> WaitingForReviewWidget {
        WaitingForReviewWidget(github: store, comments: CommentsStore(client: github.client), reminders: app, actions: app)
    }
    private func mine(_ store: GitHubStore) -> MyPullRequestsWidget {
        MyPullRequestsWidget(github: store, comments: CommentsStore(client: github.client), reminders: app, actions: app)
    }
    private func widget(_ kind: Kind, _ store: GitHubStore) -> any DashboardWidget { kind == .waiting ? waiting(store) : mine(store) }
    private func find(_ prs: [JSON], for kind: Kind) { if kind == .waiting { github.waiting = prs } else { github.mine = prs } }

    /// Draws something as in a card, and writes down what it opens.
    private func draw(_ view: some View) -> NSWindow {
        let window = WidgetWindow(id: GitHubWindow.id) { [opened] in opened.windows.append($0) }
        let browser = OpenURLAction { [opened] in opened.pages.append($0); return .handled }
        return TestSupport.draw(view.environment(\.widgetWindow, window).environment(\.openURL, browser), size: NSSize(width: 340, height: 220))
    }
    private func draw(_ widget: some DashboardWidget) -> NSWindow { draw(widget.content) }

    // MARK: What there is to show

    @Test(arguments: [(Kind.waiting, "Nobody waits for your review."), (.mine, "You have no open pull requests.")])
    private func itSaysThatThereIsNothingOnlyOnceGitHubAnswered(kind: Kind, text: String) async {
        // The other widget has something.
        find([foundJSON(1)], for: kind == .waiting ? .mine : .waiting)
        let widget = widget(kind, makeStore())
        #expect(widget.state == .loading && widget.readAt == nil)
        await widget.refresh()
        #expect(widget.state == .empty(text) && widget.problem == nil && widget.readAt == clock.now)
        find([foundJSON(2)], for: kind)
        await widget.refresh()
        #expect(widget.state == .ready)
    }

    @Test(arguments: Kind.allCases)
    private func aFailedRefreshKeepsWhatThereIsAndSaysWhy(kind: Kind) async {
        find([foundJSON(1)], for: kind)
        let widget = widget(kind, makeStore()), before = clock.now
        await widget.refresh()
        github.failure = .network
        clock.now += 300
        await widget.refresh()
        #expect(widget.state == .ready && widget.readAt == before)
        #expect(widget.problem == "Can’t read GitHub: error connecting to api.github.com.")
    }

    /// Nobody knows then what there is.
    @Test(arguments: Kind.allCases)
    private func whenGitHubWasNeverReadItSaysOnlyWhy(kind: Kind) async {
        github.failure = .network
        let widget = widget(kind, makeStore())
        await widget.refresh()
        #expect(widget.state == .loading && widget.problem == "Can’t read GitHub: error connecting to api.github.com.")
    }

    // MARK: The setup

    @Test(arguments: Kind.allCases, [FakeGitHub.Failure.loggedOut, .badToken, nil])
    private func withoutGHOrALoginItAsksForASetup(kind: Kind, failure: FakeGitHub.Failure?) async {
        github.failure = failure
        let store = makeStore(client: failure == nil ? GitHubClient(runner: github, locateGH: { nil }) : nil), widget = widget(kind, store)
        await widget.refresh()
        #expect(widget.state == .needsTool("the GitHub CLI") && widget.windowID == GitHubWindow.id)
    }

    /// The dashboard asks again when it comes to the front, and not before. A spinner until then would say that something reads.
    @Test(arguments: Kind.allCases)
    private func aLoginInTheWindowChangesNothingUntilTheNextRefresh(kind: Kind) async {
        github.failure = .loggedOut
        let store = makeStore(), widget = widget(kind, store)
        await store.refresh()
        #expect(store.setupProblem == .loggedOut && widget.state == .loading)
        await widget.refresh()
        github.failure = nil
        await store.refresh()
        #expect(store.setupProblem == nil && widget.state == .needsTool("the GitHub CLI"))
        find([foundJSON(1)], for: kind)
        await widget.refresh()
        #expect(widget.state == .ready)
    }

    /// The window may be open, with what it read before the login was gone.
    @Test(arguments: Kind.allCases)
    private func itsButtonMakesTheWindowShowTheSteps(kind: Kind) async {
        let store = makeStore(), widget = widget(kind, store)
        await store.refresh()
        github.failure = .loggedOut
        await widget.refresh()
        #expect(widget.state == .needsTool("the GitHub CLI") && store.setupProblem == nil)
        widget.setUp()
        await until { store.setupProblem != nil }
        #expect(store.setupProblem == .loggedOut)
    }

    // MARK: When it reads

    /// The dashboard refreshes both at the same moment. To read an account costs many times more.
    @Test func bothTogetherSearchOnceAndReadNoAccount() async {
        let store = makeStore(), gate = Gate()
        github.beforeAnswer = { _ in await gate.pass() }
        let refreshes = Kind.allCases.map { kind in Task { await widget(kind, store).refresh() } }
        await gate.waitForArrival()
        for _ in 0..<100 { await Task.yield() }
        await gate.open()
        for refresh in refreshes { await refresh.value }
        // One for each of the two lists.
        #expect(github.calls.count == 2 && github.calls(with: "search(").count == 2)
        // It takes seconds, so it has a spinner.
        #expect(Kind.allCases.allSatisfy { widget($0, store).refreshInterval == .seconds(300) && !widget($0, store).isQuick })
    }

    // MARK: The rows

    @Test func aRowSaysHowLongItHasWaited() async {
        github.waiting = [foundJSON(1)]
        let widget = waiting(makeStore()), old = pr(1, repo: "app", createdAt: "2026-10-17T11:00:00Z")
        let found = FoundPR(pr: old, waitingSince: at("2026-10-20T11:00:00Z"), status: nil)
        #expect(press("PR 1, app #1, · alice, · 3 days ago", in: draw(widget.row(of: found, now: clock.now))))
        await widget.refresh()
        #expect(press("PR 1, app #1, · alice, · ", in: draw(widget)) && app.marks == ["your-org/app#1"])
    }

    @Test(arguments: [
        (PRStatus.draft, "Draft"), (.conflicts, "Has conflicts"), (.checksFailed, "Checks failed"), (.changesRequested, "Changes requested"),
        (.readyToMerge, "Ready to merge"), (.checksRunning, "Checks running"), (.reviewRequired, "Review required"), (.approved, "Approved"),
    ])
    func aStatusHasItsWords(status: PRStatus, words: String) {
        let row = mine(makeStore()).row(of: FoundPR(pr: pr(29, repo: "tug"), waitingSince: clock.now, status: status))
        #expect(press("PR 29, tug #29, \(words)", in: draw(row)) && app.marks == ["your-org/tug#29"])
    }

    @Test func withoutAStatusARowHasOnlyItsNumber() async {
        github.mine = [foundJSON(1)]
        let widget = mine(makeStore())
        await widget.refresh()
        let window = draw(widget)
        #expect(press("PR 1, app #1", in: window) && !press("PR 1, app #1,", in: window))
    }

    // MARK: A click

    /// Also when the window was never open since the start of Tug, and doesn't know any account yet.
    @Test(arguments: Kind.allCases, ["your-org", "octocat", "Some-Project"])
    private func aClickShowsThePRInTheWindow(kind: Kind, owner: String) async {
        find([foundJSON(3, in: "\(owner)/beta")], for: kind)
        let store = makeStore(storage: MemoryStorage(["github.json": Data(#"{"addedOwners":["Some-Project"]}"#.utf8)])), widget = widget(kind, store)
        await widget.refresh()
        #expect(press("PR 3", in: draw(widget)) && opened.windows == ["github"] && opened.pages.isEmpty)
        // The window reads when it opens.
        await store.refresh()
        #expect(store.selectedPRID == "\(owner)/beta#3" && store.notFound == nil)
    }

    /// The window has only the accounts of the person, and would say that it can't find the PR.
    @Test(arguments: Kind.allCases)
    private func aClickOnAPRElsewhereOpensItsPage(kind: Kind) async {
        find([foundJSON(3, in: "some-project/beta")], for: kind)
        let store = makeStore(), widget = widget(kind, store)
        await store.refresh()
        await widget.refresh()
        #expect(press("PR 3", in: draw(widget)) && opened.windows.isEmpty)
        #expect(opened.pages == [URL(string: "https://github.com/some-project/beta/pull/3")!])
        await store.refresh()
        #expect(store.notFound == nil && store.selectedOwner == "your-org")
    }

    @Test(arguments: Kind.allCases)
    private func aRightClickHasTheMenuOfThePR(kind: Kind) async {
        find([foundJSON(3)], for: kind)
        let widget = widget(kind, makeStore())
        await widget.refresh()
        let window = draw(widget)
        #expect(menu(at: NSPoint(x: 170, y: 110), in: window)?.items.map(\.title) == ["Open in Browser", "Remind Me", "Run Action"])
    }

    /// The list of the window has the same menu. It draws the menus in it only when they open.
    @Test func theMenuOfAPROpensItsPageAndHasMoreMenus() {
        let others = OtherFeatures(reminders: app, actions: app), browser = OpenURLAction { [opened] in opened.pages.append($0); return .handled }
        let menu = PRMenuItems(pr: pr(3), comments: CommentsStore(client: github.client), others: others, openURL: browser)
        let window = draw(VStack { menu })
        #expect(press("Open in Browser", in: window) && opened.pages == [pr(3).url] && has(.menuButton, in: window))
    }

    /// What the person arranges will be saved under them.
    @Test func theirIDsStay() {
        let store = makeStore()
        #expect(waiting(store).id == "github.waiting" && mine(store).id == "github.mine")
    }
}
