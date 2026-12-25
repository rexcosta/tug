import Foundation
import Testing
@testable import DashboardCore

/// A store with a small made-up Jira, whose clock it uses, and settings that last as long as the test.
@MainActor struct JiraSetup {
    let jira = FakeJira()
    let defaults = MemoryDefaults()

    func makeStore() -> JiraStore {
        JiraStore(account: jira, workItems: jira, comments: jira, defaults: defaults, now: { [jira] in jira.now })
    }

    /// One that has read what shows.
    func openStore() async -> JiraStore {
        let store = makeStore()
        await store.read()
        return store
    }

    /// As when the person clicks Refresh after some minutes.
    func refresh(_ store: JiraStore, after minutes: Double = 0) async {
        jira.now += minutes * 60
        store.refresh()
        await store.read()
    }

    /// As when the person logs in to another site in Terminal.
    func switchLogin(to user: Tracker.User, items: [Tracker.WorkItem] = []) {
        jira.login = Tracker.Login(site: "other.atlassian.net", email: "sam@example.com")
        (jira.account, jira.me, jira.items, jira.comments) = (user, user, items, [])
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct JiraStoreTests {
    private let setup = JiraSetup()
    private var jira: FakeJira { setup.jira }

    @Test func itOpensOnMyWork() async {
        let store = await setup.openStore()
        #expect(store.work(in: .inProgress)?.map(\.key) == ["TEAM-412"] && store.work(in: .toDo)?.map(\.key) == ["TEAM-431", "OPS-77"])
        #expect(store.me?.name == "Sam Reed" && store.person == nil)
        #expect(store.readAt == jira.now && !store.isReading && !store.isWorkCut && store.workProblem == nil && store.mentionsProblem == nil)
    }

    @Test func itSaysWhenThereCanBeMoreWork() async {
        jira.items = (1...101).map { workItem(Tracker.WorkItemKey(project: "TEAM", number: $0)) }
        let store = await setup.openStore()
        #expect(store.work(in: .toDo)?.count == 100 && store.isWorkCut)
    }

    // MARK: Setup

    @Test func withoutAcliItSaysSoAtOnce() async {
        jira.isInstalled = false
        let store = setup.makeStore()
        #expect(store.setupProblem == .missing && jira.calls.isEmpty)
        await store.read()
        #expect(store.setupProblem == .missing && store.workProblem == nil)

        jira.isInstalled = true
        store.cameToFront()
        await store.read()
        #expect(store.setupProblem == nil && store.work(in: .toDo)?.count == 2)
    }

    @Test func loggedOutItAsksNothingElse() async {
        jira.login = nil
        let store = await setup.openStore()
        #expect(store.setupProblem == .loggedOut && jira.calls == ["login"] && store.work(in: .toDo) == nil)
    }

    @Test func aLogoutInTheMiddleShowsTheLoginStep() async {
        jira.failures["work"] = .loggedOut
        let store = await setup.openStore()
        #expect(store.setupProblem == .loggedOut && store.workProblem == nil)
    }

    @Test func aLoginIsFollowedByAReading() async {
        jira.login = nil
        let store = await setup.openStore()
        let before = store.readTrigger
        jira.forgetCalls()
        await store.logIn(to: "https://mysite.atlassian.net/jira/your-work")
        #expect(jira.calls == ["log in mysite.atlassian.net"] && store.loginState == .idle && store.readTrigger != before)
        await store.read()
        #expect(store.setupProblem == nil && store.work(in: .toDo)?.count == 2)
    }

    @Test func aWrongAddressNeverReachesAcli() async {
        let store = setup.makeStore()
        await store.logIn(to: "--web")
        #expect(jira.calls.isEmpty && store.loginState == .idle)
        #expect(store.loginError == "Enter the address of your site, such as mysite.atlassian.net.")
    }

    @Test func aLoginThatFailsSaysWhy() async {
        jira.failures["log"] = .failed("The browser was closed")
        let store = setup.makeStore()
        let before = store.readTrigger
        await store.logIn(to: "mysite")
        #expect(store.loginError == "The browser was closed" && store.loginState == .idle && store.readTrigger == before)

        jira.failures["log"] = .loggedOut
        await store.logIn(to: "mysite")
        #expect(store.loginError == "Not logged in")
        jira.failures["log"] = .notInstalled
        await store.logIn(to: "mysite")
        #expect(store.loginError == nil && store.setupProblem == .missing)
    }

    @Test(arguments: [false, true]) func aCancelledLoginChangesNothing(answersWhenCancelled: Bool) async {
        jira.answersWhenCancelled = answersWhenCancelled
        let gate = Gate()
        jira.beforeAnswer = { _ in await gate.pass() }
        let store = setup.makeStore()
        let before = store.readTrigger
        let login = Task { await store.logIn(to: "mysite") }
        await gate.waitForArrival()
        #expect(store.loginState == .waiting)
        store.cancelLogin()
        await gate.open()
        await login.value
        #expect(store.loginState == .idle && store.loginError == nil && store.readTrigger == before)
    }

    // MARK: The person

    @Test func myWorkShowsAlsoWhenNobodySaysWhoIAm() async {
        jira.me = nil
        let store = await setup.openStore()
        #expect(store.work(in: .toDo)?.count == 2 && store.workProblem == nil && store.readAt == jira.now)
        #expect(store.mentionsProblem?.hasPrefix("Jira doesn’t say who you are") == true)

        jira.failures["me"] = .timedOut
        await setup.refresh(store)
        #expect(store.work(in: .toDo)?.count == 2 && store.workProblem == nil)
        #expect(store.mentionsProblem == "The server took too long to answer")

        (jira.failures, jira.me) = ([:], .sam)
        await setup.refresh(store)
        #expect(store.mentionsProblem == nil && store.me?.name == "Sam Reed")
    }

    @Test func someoneElseHasTheirOwnWork() async {
        let store = await setup.openStore()
        store.show(Tracker.User.ann.person)
        #expect(store.work(in: .toDo) == nil && store.readAt == nil)
        await store.read()
        #expect(store.work(in: .inProgress)?.map(\.key) == ["TEAM-388"] && store.work(in: .toDo) == [])

        // Back to me at once, and nothing is asked again before my lists are old.
        store.show(nil)
        #expect(store.work(in: .inProgress)?.map(\.key) == ["TEAM-412"])
        jira.now += 9 * 60
        jira.forgetCalls()
        await store.read()
        #expect(jira.calls.isEmpty)
        jira.now += 60
        await store.read()
        #expect(jira.calls.contains("work"))
    }

    @Test(arguments: [false, true]) func thePersonChangesInTheMiddle(answersWhenCancelled: Bool) async {
        jira.answersWhenCancelled = answersWhenCancelled
        let gate = Gate()
        jira.beforeAnswer = { if $0 == "work" { await gate.pass() } }
        let store = setup.makeStore()
        let mine = Task { await store.read() }
        await gate.waitForArrival()
        store.show(Tracker.User.ann.person)
        await store.read()
        await gate.open()
        await mine.value
        #expect(store.work(in: .inProgress)?.map(\.key) == ["TEAM-388"] && store.work(in: .toDo) == [] && !store.isReading)
        store.show(nil)
        #expect(store.work(in: .toDo) == nil)
    }

    @Test func anotherLoginForgetsEverything() async {
        let store = await setup.openStore()
        store.show(Tracker.User.ann.person)
        await store.read()
        setup.switchLogin(to: .mia, items: [workItem("TEAM-431", .toDo, "Something else", of: .mia, site: "other.atlassian.net")])
        let gate = Gate()
        jira.beforeAnswer = { if $0 == "work" { await gate.pass() } }
        store.refresh()
        let reading = Task { await store.read() }
        await gate.waitForArrival()
        #expect(store.person == nil && store.work(in: .toDo) == nil && store.people.isEmpty && store.readAt == nil)
        await gate.open()
        await reading.value
        #expect(store.work(in: .toDo)?.map(\.summary) == ["Something else"] && store.me?.name == "Mia Novak")
    }

    @Test func anAnswerOfAnotherSiteIsThrownAway() async {
        jira.items = [workItem("TEAM-431", site: "other.atlassian.net")]
        let store = await setup.openStore()
        #expect(store.work(in: .toDo) == nil && store.workProblem == "acli is logged in to other.atlassian.net now" && store.readAt == nil)
    }

    // MARK: People

    @Test func teammatesComeFromMyProjects() async {
        jira.items.append(workItem("WEB-1", of: .mia))
        let store = await setup.openStore()
        #expect(store.people.map(\.name) == ["Ann Lee", "Ben Ortiz"])

        /// Whether Tug asked for the people of my projects again.
        func asked() -> Bool { jira.calls.contains { $0.contains("project in") } }
        jira.forgetCalls()
        jira.now += 11 * 60
        store.cameToFront()
        await store.read()
        #expect(jira.calls.contains("work") && !asked())
        await setup.refresh(store)
        #expect(asked())
        jira.forgetCalls()
        store.leave()
        await store.read()
        #expect(asked())
    }

    @Test func atMost30TeammatesAndTheLast10Chosen() async {
        jira.items += (1...40).map { workItem(Tracker.WorkItemKey(project: "TEAM", number: 1000 + $0), of: jiraUser("t-\($0)", "Teammate \($0)")) }
        let store = await setup.openStore()
        #expect(store.people.count == 30)
        for number in 1...11 { store.choose(JiraPerson(id: "c-\(number)", name: "Chosen \(number)")) }
        #expect(store.person?.id == "c-11" && store.people.count == 40 && !store.people.contains { $0.id == "c-1" })

        jira.items = []
        let second = await setup.openStore()
        #expect(second.people.map(\.name) == (2...11).map { "Chosen \($0)" })
        setup.switchLogin(to: .mia)
        let third = await setup.openStore()
        #expect(third.people.isEmpty)
    }

    @Test func aPersonIsFoundByTheirWork() async {
        let (alex1, alex2) = (jiraUser("alex-1", "Alex Kim"), jiraUser("alex-2", "Alex Kim"))
        jira.items += [workItem("WEB-1", of: alex2), workItem("WEB-2", of: alex1)]
        jira.others = [jiraUser("kim-1", "Kim Park")]
        let store = setup.makeStore()
        #expect(await store.find(" ann lee ") == .people([Tracker.User.ann.person]))
        // Mia has no work, but reported some.
        #expect(await store.find("Mia Novak") == .people([Tracker.User.mia.person]))
        #expect(await store.find("Alex Kim") == .people([alex1.person, alex2.person]))
        #expect(await store.find("Kim Park") == .nobody(reason: nil))
        #expect(await store.find("Nobody") == .nobody(reason: "The value 'Nobody' does not exist for the field 'assignee'."))
        jira.forgetCalls()
        #expect(await store.find("  ") == .nobody(reason: nil))
        #expect(jira.calls.isEmpty)
    }

    @Test func choosingMyselfShowsMe() async {
        let store = await setup.openStore()
        store.show(Tracker.User.ann.person)
        store.choose(Tracker.User.sam.person)
        #expect(store.person == nil && store.people.map(\.name) == ["Ann Lee", "Ben Ortiz"])
    }

    // MARK: Again and again

    @Test(arguments: ["login", "work"]) func aFailedRefreshKeepsTheLists(call: String) async {
        let store = await setup.openStore()
        let first = jira.now
        jira.failures[call] = .failed("No network")
        await setup.refresh(store, after: 11)
        #expect(store.work(in: .toDo)?.count == 2 && store.workProblem == "No network" && store.readAt == first)
        jira.failures = [:]
        await setup.refresh(store)
        #expect(store.workProblem == nil && store.mentionsProblem == nil && store.readAt == jira.now)
    }

    @Test func itReadsEvery10MinutesAndAfter1WhenItFailed() async {
        let store = setup.makeStore()
        var waits: [Duration] = []
        let before = store.readTrigger
        await store.keepFresh { waits.append($0) }
        #expect(waits == [.seconds(600)] && store.readTrigger != before)

        // A Mac that just woke up often has no network yet.
        jira.failures["login"] = .failed("No network")
        await store.keepFresh { waits.append($0) }
        #expect(waits.last == .seconds(60))

        // The lists are already some minutes old, as after a look at someone else.
        jira.failures = [:]
        await store.read()
        jira.now += 6 * 60
        jira.forgetCalls()
        await store.keepFresh { waits.append($0) }
        #expect(waits.last == .seconds(240) && jira.calls.isEmpty)
    }

    /// The window starts a new reading whenever `readTrigger` changes. So this would never end.
    @Test func aWaitThatWasCancelledStartsNoReading() async {
        let store = await setup.openStore()
        let before = store.readTrigger
        await Task { await store.keepFresh { _ in withUnsafeCurrentTask { $0?.cancel() } } }.value
        #expect(store.readTrigger == before)
    }

    @Test func withoutALoginItWaitsForThePerson() async {
        jira.login = nil
        let store = setup.makeStore()
        let before = store.readTrigger
        await store.keepFresh { _ in Issue.record("It would run acli every minute") }
        #expect(store.setupProblem == .loggedOut && store.readTrigger == before)
    }

    @Test func theFrontReadsOnlyWhatIsOld() async {
        let store = await setup.openStore()
        let before = store.readTrigger
        jira.now += 9 * 60
        store.cameToFront()
        #expect(store.readTrigger == before)
        jira.now += 2 * 60
        store.cameToFront()
        #expect(store.readTrigger != before)
    }

    @Test func closingTheWindowGoesBackToMe() async {
        let store = await setup.openStore()
        let gate = Gate()
        jira.beforeAnswer = { if $0.hasPrefix("search") { await gate.pass() } }
        store.show(Tracker.User.ann.person)
        let reading = Task { await store.read() }
        await gate.waitForArrival()
        reading.cancel()
        store.leave()
        await gate.open()
        await reading.value
        #expect(store.person == nil && store.work(in: .toDo)?.count == 2 && !store.isReading)
        jira.forgetCalls()
        await store.read()
        #expect(jira.calls.contains("work"))
    }
}
