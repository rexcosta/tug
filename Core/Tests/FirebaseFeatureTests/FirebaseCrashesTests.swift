import Foundation
import Testing
import TestSupport
@testable import FirebaseFeature

@MainActor @Suite struct FirebaseCrashesTests {
    private let setup = FirebaseSetup()
    private var firebase: FakeFirebase { setup.firebase }

    private func count(_ name: Firebase.CrashReport.Name) -> Int { firebase.reports.count { $0.name == name } }

    // MARK: The dashboard

    @Test func aWeekShowsTheNumbersTheIssuesTheVersionsAndABarForEachDay() async throws {
        let store = await setup.openStore()
        let dashboard = try #require(store.dashboard)
        #expect(dashboard.summary == CrashSummary(events: 154, affectedUsers: 2, crashFreeUsers: 99.5, crashFreeSessions: 99.5))
        #expect(dashboard.issues.rows.map(\.id) == ["a1"] && dashboard.versions?.map(\.name) == ["2.0 (20)"])
        #expect(dashboard.bars.map(\.events) == [24, 24, 24, 24, 24, 24, 10] && dashboard.problem == nil && !store.isReading)
        #expect(count(.appSummary) == 8 && count(.topIssues) == 1 && count(.releaseVersions) == 1)
    }

    /// Otherwise the bars wouldn't add up to the number on top.
    @Test func everyReportCountsTheSameTime() async throws {
        setup.clock.now = at("2026-12-24T10:00:42Z")
        let store = await setup.openStore()
        let time = try #require(store.dashboard).time
        #expect(time == DateInterval(start: at("2026-12-18T00:00:00Z"), end: at("2026-12-24T10:00:00Z")))
        let whole = firebase.reports.filter { $0.start == time.start && $0.end == time.end }
        #expect(Set(whole.map(\.name)) == [.appSummary, .topIssues, .releaseVersions])
        #expect(firebase.reports.compactMap(\.end).max() == time.end && firebase.reports.compactMap(\.start).min() == time.start)
    }

    @Test func anotherPeriodOrKindIsReadToo() async throws {
        let store = await setup.openStore()
        let before = store.readTrigger
        store.period = .day
        #expect(store.readTrigger != before && store.dashboard == nil)
        await store.read()
        #expect(store.dashboard?.bars.count == 8)
        firebase.forgetCalls()
        store.kind = .nonFatals
        await store.read()
        // The crash-free numbers and the versions are about crashes all the same.
        #expect(store.dashboard?.summary.crashFreeUsers == 99.5 && store.dashboard?.versions?.first?.crashFreeUsers == 99.5)
        #expect(firebase.reports.count { $0.kinds == [.nonFatal] } == 10 && firebase.reports.count { $0.kinds == [.crash] } == 2)
    }

    /// The window scrolls to its top when this changes, so coming back from an issue and new numbers must leave it alone.
    @Test func onlyAnotherAppPeriodOrKindIsAnotherQuery() async throws {
        let store = await setup.openStore()
        let query = try #require(store.query)
        store.openIssue = store.dashboard?.issues.rows.first
        store.refresh()
        #expect(store.openIssue != nil && store.query == query)
        store.period = .day
        #expect(store.query == CrashQuery(app: query.app, period: .day, kind: query.kind))
    }

    /// An app that can't be read costs two runs, and not one for each bar too.
    @Test func whenTheNumbersCantBeReadNothingElseIsAsked() async {
        firebase.failures = ["appSummary": .failed("The caller does not have permission")]
        let store = await setup.openStore()
        #expect(store.dashboard == nil && store.dashboardProblem == "The caller does not have permission")
        #expect(firebase.reports.map(\.name.description).sorted() == ["appSummary", "topIssues"])
    }

    @Test func atMostFourRunAtOnce() async {
        firebase.beforeAnswer = { _ in try? await Task.sleep(for: .milliseconds(5)) }
        setup.defaults.set("month", forKey: "firebasePeriod")
        let store = await setup.openStore()
        #expect(store.dashboard?.bars.count == 30 && store.dashboard?.bars.allSatisfy { $0.events != nil } == true)
        #expect(firebase.mostAtOnce == 4)
    }

    /// A store that reads while the test goes on.
    private func startReading(_ store: FirebaseStore) -> Task<Void, Never> {
        store.selectedProjectID = "harbor"
        store.allowReading()
        return Task { await store.read() }
    }

    @Test func theNewestBarsAreAskedFirst() async {
        let gate = Gate()
        firebase.beforeReport = { if $0.name == .releaseVersions || $0.duration == 24 || $0.duration == 10 { await gate.pass() } }
        let store = setup.makeStore()
        let reading = startReading(store)
        await until { firebase.reports.count == 6 }
        let first = firebase.reports.filter { $0.name == .appSummary }.compactMap(\.start).filter { $0 > at("2026-12-18T00:00:00Z") }
        #expect(Set(first) == [at("2026-12-24T00:00:00Z"), at("2026-12-23T00:00:00Z"), at("2026-12-22T00:00:00Z")])
        await gate.open()
        await reading.value
    }

    @Test func eachBarShowsAsSoonAsItIsThere() async {
        let gate = Gate()
        firebase.beforeReport = { if $0.isDay("2026-12-18") { await gate.pass() } }
        let store = setup.makeStore()
        let reading = startReading(store)
        await until { store.dashboard?.bars.count { $0.events != nil } == 6 }
        #expect(store.dashboard?.bars.map(\.events) == [nil, 24, 24, 24, 24, 24, 10] && store.isReading)
        await gate.open()
        await reading.value
        #expect(store.dashboard?.bars.first?.events == 24)
    }

    // MARK: When it reads

    @Test func whatIsLessThanFiveMinutesOldIsntReadAgain() async {
        let store = await setup.openStore()
        firebase.forgetCalls()
        setup.clock.now += 299
        await store.read()
        #expect(firebase.calls.isEmpty)
        setup.clock.now += 1
        await store.read()
        #expect(Set(firebase.calls) == ["projects", "apps harbor", "appSummary", "topIssues", "releaseVersions"])
    }

    @Test func aRefreshReadsEverythingAgain() async {
        let store = await setup.openStore()
        firebase.forgetCalls()
        firebase.rows = { $0.name == .appSummary ? [row(nil, events: 5)] : nil }
        let before = store.readTrigger
        store.refresh()
        #expect(store.readTrigger != before)
        await store.read()
        #expect(firebase.reports.count == 10 && firebase.calls.contains("projects") && firebase.calls.contains("apps harbor"))
        #expect(store.dashboard?.summary.events == 5 && store.dashboard?.bars.map(\.events) == Array(repeating: 5, count: 7))
        // Once is enough.
        firebase.forgetCalls()
        await store.read()
        #expect(firebase.calls.isEmpty)
    }

    @Test func theOldNumbersStayWhileNewOnesAreReadAndWhenThatFails() async {
        let store = await setup.openStore()
        let gate = Gate()
        firebase.failures = ["topIssues": .failed("No network")]
        firebase.beforeAnswer = { if $0 == "appSummary" { await gate.pass() } }
        store.refresh()
        let reading = Task { await store.read() }
        await gate.waitForArrival()
        #expect(store.isReading && store.dashboard?.summary.events == 154 && store.dashboardProblem == nil)
        await gate.open()
        await reading.value
        #expect(!store.isReading && store.dashboard?.summary.events == 154 && store.dashboardProblem == "No network")
    }

    /// They would otherwise go away, and come back one by one.
    @Test func theOldBarsAndVersionsStayUntilEachIsReadAgain() async {
        let store = await setup.openStore()
        let gate = Gate()
        firebase.beforeReport = { if $0.name == .releaseVersions || $0.duration <= 24 { await gate.pass() } }
        firebase.rows = { $0.name == .appSummary ? [row(nil, events: 5)] : nil }
        setup.clock.now = at("2026-12-25T10:00:00Z")
        let reading = Task { await store.read() }
        await until { store.dashboard?.summary.events == 5 }
        // The first day is gone, and today has no old bar.
        #expect(store.dashboard?.bars.map(\.events) == [24, 24, 24, 24, 24, 10, nil] && store.dashboard?.versions?.count == 1)
        firebase.failures = ["releaseVersions": .timedOut]
        await gate.open()
        await reading.value
        #expect(store.dashboard?.bars.map(\.events) == Array(repeating: 5, count: 7))
        #expect(store.dashboard?.versions?.count == 1 && store.dashboard?.problem == "Firebase took too long to answer")
    }

    /// The person selects another app while a bar of this one is still read.
    @Test func whatIsMissingIsReadWhenThePersonComesBack() async {
        let gate = Gate(), androidGate = Gate()
        firebase.beforeReport = { if $0.isDay("2026-12-21") { await ($0.app == .iOS ? gate : androidGate).pass() } }
        let store = setup.makeStore()
        let first = startReading(store)
        await until { store.dashboard?.bars.count { $0.events != nil } == 6 && store.dashboard?.versions != nil }

        store.select(app: .android)
        let second = Task { await store.read() }
        await androidGate.waitForArrival()
        await gate.open()
        await first.value
        // The end of the first one says nothing about the second.
        #expect(store.isReading)
        await androidGate.open()
        await second.value
        #expect(store.dashboard?.bars.map(\.events) == [24, 24, 24, 24, 24, 24, 10] && !store.isReading)

        firebase.forgetCalls()
        store.select(app: .iOS)
        #expect(store.dashboard?.bars.map(\.events) == [24, 24, 24, nil, 24, 24, 10] && store.dashboard?.problem == nil)
        await store.read()
        #expect(store.dashboard?.bars[3].events == 24 && firebase.reports.count == 1 && firebase.reports[0].isDay("2026-12-21"))
    }

    /// The second bar of yesterday's dashboard is the first one of today's.
    @Test func aLateAnswerDoesntLandInTheWrongDay() async {
        let gate = Gate()
        firebase.answersWhenCancelled = true
        firebase.beforeReport = { if $0.isDay("2026-12-19") { await gate.pass() } }
        let store = setup.makeStore()
        let first = startReading(store)
        await until { store.dashboard?.bars.count { $0.events != nil } == 6 }

        firebase.beforeReport = { _ in }
        firebase.rows = { $0.name == .appSummary ? [row(nil, events: 5)] : nil }
        setup.clock.now = at("2026-12-25T10:00:00Z")
        await store.read()
        await gate.open()
        await first.value
        #expect(store.dashboard?.bars.map(\.events) == Array(repeating: 5, count: 7))
    }

    @Test func closingTheWindowEndsTheReadingWithoutAProblem() async {
        let gate = Gate()
        firebase.beforeAnswer = { if $0 == "topIssues" { await gate.pass() } }
        let store = setup.makeStore()
        store.selectedProjectID = "harbor"
        store.allowReading()
        let window = Task { await store.read() }
        await gate.waitForArrival()
        window.cancel()
        await gate.open()
        await window.value
        #expect(!store.isReading && store.dashboard == nil && store.dashboardProblem == nil && count(.releaseVersions) == 0)
    }

    // MARK: When a part fails

    @Test func aBarThatCantBeReadLeavesTheOthers() async {
        firebase.failsReport = { $0.isDay("2026-12-20") ? .timedOut : nil }
        let store = await setup.openStore()
        #expect(store.dashboard?.bars.map(\.events) == [24, 24, nil, 24, 24, 24, 10])
        #expect(store.dashboard?.problem == "Firebase took too long to answer" && store.dashboardProblem == nil)

        firebase.failsReport = { _ in nil }
        firebase.forgetCalls()
        await store.read()
        #expect(store.dashboard?.bars[2].events == 24 && store.dashboard?.problem == nil && firebase.calls == ["appSummary"])
    }

    /// What an old dashboard still misses would only fail too.
    @Test func afterARefreshThatFailsTheOldBarsArentAskedEither() async {
        firebase.failsReport = { $0.isDay("2026-12-20") ? .timedOut : nil }
        let store = await setup.openStore()
        firebase.failures = ["topIssues": .failed("No network")]
        firebase.forgetCalls()
        store.refresh()
        await store.read()
        #expect(firebase.reports.allSatisfy { $0.duration > 24 } && store.dashboardProblem == "No network" && store.dashboard != nil)
    }

    /// As when the network goes away. Each run would only fail too.
    @Test func afterFourFailuresTheOtherBarsArentAsked() async {
        setup.defaults.set("month", forKey: "firebasePeriod")
        firebase.failsReport = { $0.name == .appSummary && $0.duration <= 24 ? .failed("No network") : nil }
        let store = await setup.openStore()
        #expect(store.dashboard?.problem == "No network" && count(.appSummary) < 10)
    }

    @Test func aLoginThatEndsBetweenTheBarsShowsTheSetup() async {
        firebase.failsReport = { $0.isDay("2026-12-23") ? .loggedOut : nil }
        let store = await setup.openStore()
        #expect(store.setupProblem == .loggedOut && store.dashboard?.problem == nil)
    }

    // MARK: An issue

    private func openIssue() async throws -> FirebaseStore {
        firebase.crashEvents = [crashEvent("e1"), crashEvent("e2")]
        let store = await setup.openStore()
        firebase.forgetCalls()
        let before = store.readTrigger
        store.openIssue = try #require(store.dashboard?.issues.rows.first)
        #expect(store.readTrigger != before)
        await store.read()
        return store
    }

    @Test func anIssueShowsItsEventsAndWhereTheyHappened() async throws {
        firebase.rows = { $0.name == .topAppleDevices ? [row(.device(device("d", "iPhone 16 Pro")), events: 3)] : nil }
        let store = try await openIssue()
        #expect(store.details?.events?.map(\.id) == ["e1", "e2"] && store.details?.problem == nil)
        #expect(store.details?.shares == [
            .versions: [CrashShare(name: "2.0 (20)", events: 154)], .devices: [CrashShare(name: "iPhone 16 Pro", events: 3)], .systems: [],
        ])
        #expect(firebase.calls.sorted() == ["events", "topAppleDevices", "topOperatingSystems", "topVersions"])
        // As the row that the person clicked.
        #expect(Set(firebase.reports.map(\.start)) == [at("2026-12-18T00:00:00Z")] && Set(firebase.reports.map(\.end)) == [at("2026-12-24T10:00:00Z")])
    }

    @Test func goingBackAndOpeningTheIssueAgainAsksNothing() async throws {
        let store = try await openIssue()
        let issue = store.openIssue
        firebase.forgetCalls()
        store.openIssue = nil
        #expect(store.details == nil)
        await store.read()
        store.openIssue = issue
        await store.read()
        #expect(firebase.calls.isEmpty && store.details?.events?.count == 2)
    }

    @Test func aRefreshOfAnIssueReadsItsNumbersToo() async throws {
        let store = try await openIssue()
        firebase.forgetCalls()
        firebase.rows = { $0.name == .topIssues ? [row(.issue(crashIssue("a1")), events: 200, users: 90)] : nil }
        store.refresh()
        await store.read()
        #expect(store.openIssue?.events == 200 && store.openIssue?.affectedUsers == 90)
        #expect(firebase.reports.map(\.name.description).sorted() == [
            "appSummary", "events", "topAppleDevices", "topIssues", "topOperatingSystems", "topVersions",
        ])
    }

    @Test func aPartOfAnIssueThatCantBeReadLeavesTheOthers() async throws {
        firebase.failures = ["events": .timedOut]
        let store = try await openIssue()
        #expect(store.details?.events == nil && store.details?.shares[.versions]?.count == 1)
        #expect(store.details?.problem == "Firebase took too long to answer")
        firebase.failures = [:]
        firebase.forgetCalls()
        await store.read()
        #expect(store.details?.events?.count == 2 && store.details?.problem == nil && firebase.calls == ["events"])
    }

    @Test func anotherProjectClosesTheIssue() async throws {
        let store = try await openIssue()
        store.selectedProjectID = "lumen"
        #expect(store.openIssue == nil)
    }
}

extension FakeFirebase.ReportCall {
    /// In hours.
    fileprivate var duration: Double { (end ?? .now).timeIntervalSince(start ?? .now) / 3600 }
    /// Whether it asks for the bar of this day.
    fileprivate func isDay(_ day: String) -> Bool { start == at("\(day)T00:00:00Z") && duration <= 24 }
}

/// Reads a real app through the installed `firebase`:
/// LIVE_FIREBASE_APP=1:1234567890:ios:321abc456def7890 swift test --filter LiveFirebaseTests
/// Like Tug, it turns on the Crashlytics API of the app's project when that is off.
@MainActor @Suite(.timeLimit(.minutes(5))) struct LiveFirebaseTests {
    nonisolated static let app = ProcessInfo.processInfo.environment["LIVE_FIREBASE_APP"]

    @Test(.enabled(if: app != nil)) func googlesAnswersFillTheWindow() async throws {
        let firebase = Firebase(), app = try #require(Firebase.AppID(Self.app!))
        let store = FirebaseStore(
            account: firebase.account, projects: firebase.projects, apps: firebase.apps, crashlytics: firebase.crashlytics,
            defaults: MemoryDefaults(), now: Date.init, calendar: .current
        )
        await store.read()
        #expect(store.setupProblem == nil && store.projectsProblem == nil)
        store.selectedProjectID = try #require(store.projects?.first { $0.number == app.projectNumber }).id
        store.select(app: app)
        store.allowReading()
        await store.read()
        #expect(store.selectedApp?.id == app && store.dashboardProblem == nil)

        let dashboard = try #require(store.dashboard)
        #expect(dashboard.problem == nil && dashboard.versions != nil)
        let events = dashboard.bars.compactMap(\.events)
        #expect(events.count == dashboard.bars.count)
        // Phones send some events late, also while this reads.
        #expect(abs(events.reduce(0, +) - dashboard.summary.events) <= 5 + dashboard.summary.events / 50)
        print("live:", dashboard.summary, "bars:", events, "versions:", dashboard.versions?.map(\.name) ?? [], "issues:", dashboard.issues.total)

        store.openIssue = dashboard.issues.rows.first
        guard store.openIssue != nil else { return }
        await store.read()
        let details = try #require(store.details)
        #expect(details.problem == nil && details.events?.isEmpty == false && details.shares.count == CrashSplit.allCases.count)
        print("live issue:", details.events?.count ?? 0, "events,", details.events?.first?.stackTraceText.count ?? 0, "characters of stack trace")
    }
}
