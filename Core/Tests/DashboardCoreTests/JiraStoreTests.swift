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

    /// As when someone comments at this time of the day.
    func comment(_ id: String, on key: Tracker.WorkItemKey, by author: Tracker.User = .ann, at time: String, mentions: [Tracker.User] = []) {
        jira.comments.append(jiraComment(id, on: key, by: author, "2026-12-24T\(time):00Z", mentions: mentions))
    }

    /// For at most 3 seconds.
    func waitUntil(_ isDone: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(3)
        while !isDone(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(1)) }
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
        jira.items += [workItem("WEB-1", of: .mia), workItem("API-1", of: jiraUser("kim-1", "Kim Park"))]
        setup.comment("50", on: "API-1", at: "10:00", mentions: [.sam])
        let store = await setup.openStore()
        #expect(store.people.map(\.name) == ["Ann Lee", "Ben Ortiz", "Kim Park"])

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
        jira.items += [workItem("WEB-1", of: alex2), workItem("WEB-2", of: alex1), workItem("WEB-3", of: alex1)]
        jira.others = [jiraUser("kim-1", "Kim Park")]
        let store = setup.makeStore()
        #expect(await store.find(" ann lee ") == .people([.init(person: Tracker.User.ann.person, item: jira.items[3])]))
        // Mia has no work, but reported some. The first is the one that changed last.
        #expect(await store.find("Mia Novak") == .people([.init(person: Tracker.User.mia.person, item: jira.items[1])]))
        // They have the same name, so their work tells them apart.
        #expect(await store.find("Alex Kim") == .people([.init(person: alex1.person, item: jira.items[7]), .init(person: alex2.person, item: jira.items[6])]))
        #expect(await store.find("Kim Park") == .nobody(reason: nil))
        #expect(await store.find("Nobody") == .nobody(reason: "The value 'Nobody' does not exist for the field 'assignee'."))
        jira.forgetCalls()
        #expect(await store.find("  ") == .nobody(reason: nil))
        #expect(jira.calls.isEmpty)
    }

    @Test func theShownPersonIsAlwaysInTheMenu() async {
        let store = await setup.openStore()
        store.show(Tracker.User.ann.person)
        // Ann finished everything.
        jira.items.removeAll { $0.assignee?.id == "ann-1" }
        await setup.refresh(store)
        #expect(store.people.map(\.name) == ["Ann Lee", "Ben Ortiz"])
        store.show(nil)
        #expect(store.people.map(\.name) == ["Ben Ortiz"])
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

@MainActor @Suite(.timeLimit(.minutes(1))) struct JiraStoreMentionTests {
    private let setup = JiraSetup()
    private var jira: FakeJira { setup.jira }

    // MARK: Reading

    @Test func theNewestComesFirstAndOldOnesAreNotEvenRead() async {
        let store = await setup.openStore()
        #expect(store.mentions?.map(\.id) == ["TEAM-431", "OPS-77", "TEAM-388"] && store.mentions?[1].comments.count == 2)
        #expect(!jira.calls.contains("comments TEAM-350"))
        #expect(!store.hasNoMentions && store.unreadable == nil && !store.mayMissMentions)
    }

    @Test func onlyWhatChangedIsReadAgain() async {
        let store = await setup.openStore()
        jira.forgetCalls()
        await setup.refresh(store, after: 10)
        #expect(store.mentions?.count == 3 && jira.calls("comments") == [])

        setup.comment("50", on: "TEAM-412", at: "12:12", mentions: [.sam])
        await setup.refresh(store, after: 10)
        #expect(store.mentions?.map(\.id) == ["TEAM-412", "TEAM-431", "OPS-77", "TEAM-388"] && jira.calls("comments") == ["comments TEAM-412"])

        // Nothing happened on it for 30 days, until now.
        jira.forgetCalls()
        setup.comment("51", on: "TEAM-350", at: "12:25", mentions: [.sam])
        await setup.refresh(store, after: 10)
        #expect(store.mentions?.first?.id == "TEAM-350" && jira.calls("comments") == ["comments TEAM-350"])
    }

    @Test func aClockThatGoesBackIsNoProblem() async {
        let store = await setup.openStore()
        await setup.refresh(store, after: -30)
        #expect(store.mentions?.count == 3 && store.mentionsProblem == nil)
    }

    @Test func atMost6RunAtOnce() async {
        jira.items = (1...20).map { workItem(Tracker.WorkItemKey(project: "TEAM", number: $0)) }
        jira.comments = jira.items.enumerated().map { jiraComment("\($0)", on: $1.key, "2026-12-24T10:00:00Z", mentions: [.sam]) }
        jira.beforeAnswer = { if $0.hasPrefix("comments") { try? await Task.sleep(for: .milliseconds(5)) } }
        let store = await setup.openStore()
        #expect(jira.mostAtOnce("comments") == 6 && store.mentions?.count == 20)
    }

    @Test func rowsShowAsSoonAsTheyAreRead() async {
        let gate = Gate()
        jira.beforeAnswer = { if $0 == "comments OPS-77" { await gate.pass() } }
        let store = setup.makeStore()
        let reading = Task { await store.read() }
        await setup.waitUntil { store.mentions?.count == 2 }
        #expect(store.isReading && store.mentions?.map(\.id) == ["TEAM-431", "TEAM-388"])
        await gate.open()
        await reading.value
        #expect(store.mentions?.count == 3)
    }

    @Test func whatFailedIsSaidAndTriedAgain() async {
        jira.failures["comments OPS-77"] = .timedOut
        let store = await setup.openStore()
        #expect(store.mentions?.count == 2 && store.unreadable == .init(count: 1, reason: "The server took too long to answer"))
        jira.failures = [:]
        await setup.refresh(store)
        #expect(store.mentions?.count == 3 && store.unreadable == nil)
    }

    @Test func aRowStaysWhenItsNewCommentsCanNotBeRead() async {
        let store = await setup.openStore()
        setup.comment("50", on: "OPS-77", by: .ben, at: "12:05", mentions: [.sam])
        jira.failures["comments"] = .timedOut
        await setup.refresh(store, after: 10)
        #expect(store.mentions?.count == 3 && store.unreadable?.count == 1)

        // Long after it changed, Tug still knows that it didn't see the change.
        jira.failures = [:]
        await setup.refresh(store, after: 60)
        #expect(store.mentions?.first?.id == "OPS-77" && store.mentions?.first?.comments.count == 3 && store.unreadable == nil)
    }

    @Test func nothingReadNeverLooksLikeNone() async {
        jira.failures["comments"] = .failed("No network")
        let store = await setup.openStore()
        #expect(store.mentions == nil && !store.hasNoMentions && store.unreadable == .init(count: 3, reason: "No network"))

        jira.failures = ["mentions": .failed("No network")]
        let second = await setup.openStore()
        #expect(second.mentions == nil && !second.hasNoMentions && second.mentionsProblem == "No network" && second.readAt == nil)
        #expect(second.work(in: .toDo)?.count == 2)
    }

    @Test func itSaysWhenThereAreNone() async {
        jira.comments = []
        let store = setup.makeStore()
        #expect(store.mentions == nil && !store.hasNoMentions)
        await store.read()
        #expect(store.mentions == [] && store.hasNoMentions)
    }

    @Test func aLogoutInTheMiddleShowsTheLoginStep() async {
        jira.failures["comments"] = .loggedOut
        let store = await setup.openStore()
        #expect(store.setupProblem == .loggedOut && store.unreadable == nil && store.mentionsProblem == nil)
    }

    @Test func aReadingThatWasCancelledGoesOnLater() async {
        let gate = Gate()
        jira.beforeAnswer = { if $0 == "comments OPS-77" || $0 == "comments TEAM-388" { await gate.pass() } }
        let store = setup.makeStore()
        let reading = Task { await store.read() }
        await setup.waitUntil { store.mentions?.count == 1 }
        reading.cancel()
        await gate.open()
        await reading.value
        #expect(store.mentions?.map(\.id) == ["TEAM-431"])

        jira.forgetCalls()
        await store.read()
        #expect(jira.calls("comments").sorted() == ["comments OPS-77", "comments TEAM-388"] && store.mentions?.count == 3)
    }

    /// The first two: how many work items Jira finds, and how many comments each has. Then how old the oldest is, in days.
    @Test(arguments: [(100, 1, 3, true), (99, 1, 3, false), (1, 100, 3, true), (1, 100, 40, false), (1, 99, 3, false)])
    func itSaysWhenSomeMayBeMissing(items: Int, commentsOnEach: Int, daysOfTheOldest: Double, mayMiss: Bool) async {
        jira.items = (1...items).map { workItem(Tracker.WorkItemKey(project: "TEAM", number: $0), of: .ann) }
        let oldest = jira.now - daysOfTheOldest * 86_400
        jira.comments = jira.items.flatMap { item in
            (0..<commentsOnEach).map { number in
                Tracker.Comment(
                    id: "\(item.key) \(number)", workItem: item.key, author: .ann, body: "", mentions: ["sam-1"],
                    createdAt: number == 0 ? oldest : jira.now - 3_600, updatedAt: jira.now
                )
            }
        }
        let store = await setup.openStore()
        #expect(store.mayMissMentions == mayMiss && !store.hasNoMentions)
    }

    @Test func oldWorkItemsMeanThatNoneIsMissing() async {
        jira.items = (1...100).map { workItem(Tracker.WorkItemKey(project: "TEAM", number: $0), of: .ann) }
        jira.comments = jira.items.enumerated().map { number, item in
            jiraComment("\(number)", on: item.key, number == 0 ? "2026-11-01T10:00:00Z" : "2026-12-24T10:00:00Z", mentions: [.sam])
        }
        let store = await setup.openStore()
        #expect(store.mentions?.count == 99 && !store.mayMissMentions)
    }

    @Test func someoneElseHasMentionsButNoNewOnes() async {
        let store = await setup.openStore()
        setup.comment("50", on: "TEAM-412", by: .ben, at: "12:10", mentions: [.ann, .sam])
        await setup.refresh(store, after: 20)
        #expect(store.newCount == 1)
        store.show(Tracker.User.ann.person)
        await store.read()
        #expect(store.mentions?.map(\.id) == ["TEAM-412"] && !store.isNew(store.mentions![0]) && store.newCount == 1)
    }

    // MARK: What is new

    @Test func onlyLaterMentionsAreNew() async {
        let store = await setup.openStore()
        #expect(store.newCount == 0)
        setup.comment("50", on: "TEAM-412", at: "12:10", mentions: [.sam])
        await setup.refresh(store, after: 20)
        #expect(store.newCount == 1 && store.isNew(store.mentions![0]) && !store.isNew(store.mentions![1]))
    }

    @Test func aPartThatFailedTheFirstTimeIsNotNewLater() async {
        jira.failures["comments"] = .timedOut
        let store = await setup.openStore()
        jira.failures = [:]
        await setup.refresh(store, after: 10)
        #expect(store.mentions?.count == 3 && store.newCount == 0)
    }

    @Test func whatIsReadStaysReadAfterARestart() async {
        let store = await setup.openStore()
        setup.comment("50", on: "TEAM-412", at: "12:10", mentions: [.sam])
        setup.comment("51", on: "TEAM-388", at: "12:11", mentions: [.sam])
        await setup.refresh(store, after: 20)
        #expect(store.newCount == 2)
        store.setRead(true, "TEAM-412")
        #expect(store.newCount == 1)
        let second = await setup.openStore()
        #expect(second.newCount == 1 && second.isNew(second.mentions![0]) && !second.isNew(second.mentions![1]))

        // Another login starts with nothing new, and later the first one is as it was.
        let mine = (jira.login, jira.items, jira.comments)
        setup.switchLogin(to: .sam, items: [workItem("TEAM-412", site: "other.atlassian.net")])
        setup.comment("50", on: "TEAM-412", at: "12:19", mentions: [.sam])
        await setup.refresh(second, after: 1)
        #expect(second.mentions?.count == 1 && second.newCount == 0)
        (jira.login, jira.items, jira.comments) = mine
        await setup.refresh(second, after: 1)
        #expect(second.mentions?.count == 4 && second.newCount == 1)
    }

    @Test func aRowIsMarkedAsAWhole() async {
        let store = await setup.openStore()
        store.setRead(false, "OPS-77")
        #expect(store.newCount == 1 && store.isNew(store.mentions![1]))
        store.setRead(true, "OPS-77")
        #expect(store.newCount == 0)
        store.setRead(false, "OPS-77")
        store.setRead(false, "TEAM-388")
        // Someone else shows, but it is still my menu.
        store.show(Tracker.User.ann.person)
        store.markAllAsRead()
        #expect(store.newCount == 0)
    }

    @Test func marksGoWithTheirMentions() async throws {
        let store = await setup.openStore()
        store.setRead(false, "OPS-77")
        /// How many marks the preferences keep.
        func saved() throws -> Int {
            let data = try #require(setup.defaults.data(forKey: "jira mysite.atlassian.net/sam@example.com"))
            return String(decoding: data, as: UTF8.self).matches(of: /"isRead"/).count
        }
        #expect(try saved() == 2)
        jira.now += 31 * 86_400
        store.choose(Tracker.User.ann.person)
        #expect(try saved() == 0)
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct JiraStoreItemTests {
    private let setup = JiraSetup()
    private var jira: FakeJira { setup.jira }

    /// As when the person selects a row and stays on it.
    private func select(_ selection: JiraStore.Selection, in store: JiraStore) async {
        store.selection = selection
        await store.readItem { _ in }
    }

    /// One with a new mention on TEAM-412.
    private func openStoreWithNewMention() async -> JiraStore {
        let store = await setup.openStore()
        setup.comment("50", on: "TEAM-412", at: "12:10", mentions: [.sam])
        await setup.refresh(store, after: 20)
        return store
    }

    @Test func whatTheListHasShowsAtOnce() async {
        let store = await setup.openStore()
        #expect(store.page == nil)
        jira.forgetCalls()
        store.selection = .work("TEAM-431")
        #expect(store.page?.title == "Crash when saving a draft offline" && store.page?.item?.description == "The app quits when the network drops.")
        #expect(store.page?.comments?.count == 2 && store.page?.item?.details == nil)
        await store.readItem { _ in }
        #expect(store.page?.item?.details?.updatedAt == at("2026-12-24T11:40:00Z") && store.page?.problem == nil)
        #expect(jira.calls.sorted() == ["comments TEAM-431", "item TEAM-431"])
    }

    @Test func commentsThatNobodyReadYetAreNotNone() async {
        let store = await setup.openStore()
        store.selection = .work("TEAM-412")
        #expect(store.page?.item != nil && store.page?.comments == nil)
        await store.readItem { _ in }
        #expect(store.page?.comments == [])
    }

    @Test func aRowThatIsPassedIsNeitherReadNorMarked() async {
        let store = await openStoreWithNewMention()
        jira.forgetCalls()
        store.selection = .mention("TEAM-412")
        var waits: [Duration] = []
        await Task {
            await store.readItem { wait in
                waits.append(wait)
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }.value
        #expect(waits == [.milliseconds(300)] && jira.calls.isEmpty && store.newCount == 1)
    }

    @Test func selectingAMentionMarksItAsRead() async {
        let store = await openStoreWithNewMention()
        await select(.work("TEAM-412"), in: store)
        #expect(store.newCount == 1)
        let before = store.itemTrigger
        store.selection = .mention("TEAM-412")
        #expect(store.itemTrigger != before)
        await store.readItem { _ in }
        #expect(store.newCount == 0)
    }

    @Test func aRowOfSomeoneElseLeavesMyMentionNew() async {
        let store = await setup.openStore()
        setup.comment("50", on: "TEAM-412", by: .ben, at: "12:10", mentions: [.ann, .sam])
        await setup.refresh(store, after: 20)
        store.show(Tracker.User.ann.person)
        await store.read()
        await select(.mention("TEAM-412"), in: store)
        #expect(store.page?.focus == "50" && store.newCount == 1)
        store.show(nil)
        await select(.mention("TEAM-412"), in: store)
        #expect(store.newCount == 0)
    }

    @Test func aMentionThatComesToTheSelectedRowIsNew() async {
        let store = await setup.openStore()
        await select(.mention("TEAM-431"), in: store)
        setup.comment("50", on: "TEAM-431", at: "12:10", mentions: [.sam])
        await setup.refresh(store, after: 20)
        await store.readItem { _ in }
        #expect(store.newCount == 1 && store.page?.comments?.count == 3)
        await select(.work("TEAM-412"), in: store)
        await select(.mention("TEAM-431"), in: store)
        #expect(store.newCount == 0)
    }

    @Test func itIsReadAgainAfter5MinutesAndInEachRound() async {
        let store = await setup.openStore()
        await select(.work("TEAM-431"), in: store)
        jira.forgetCalls()
        jira.now += 4 * 60
        await store.readItem { _ in }
        #expect(jira.calls.isEmpty)
        jira.now += 2 * 60
        await store.readItem { _ in }
        #expect(jira.calls.count == 2)
        let before = store.itemTrigger
        store.refresh()
        #expect(store.itemTrigger != before)
        await store.readItem { _ in Issue.record("The person already looks at it") }
        #expect(jira.calls.count == 4)
    }

    @Test func whenItFailsTheOldTextStays() async {
        let store = await setup.openStore()
        await select(.work("TEAM-431"), in: store)
        jira.failures["item"] = .timedOut
        store.refresh()
        await store.readItem { _ in }
        #expect(store.page?.item?.details != nil && store.page?.comments?.count == 2 && store.page?.problem == "The server took too long to answer")
        // Another try in the same round: it wasn't read, so it is still old.
        jira.failures = [:]
        await store.readItem { _ in }
        #expect(store.page?.problem == nil)
    }

    @Test func theWorkItemShowsWithoutItsComments() async {
        jira.failures["comments TEAM-412"] = .timedOut
        let store = await setup.openStore()
        await select(.work("TEAM-412"), in: store)
        #expect(store.page?.item?.details != nil && store.page?.comments == nil && store.page?.problem == "The server took too long to answer")
    }

    @Test func aLogoutShowsTheLoginStep() async {
        let store = await setup.openStore()
        jira.failures["item"] = .loggedOut
        await select(.work("TEAM-431"), in: store)
        #expect(store.setupProblem == .loggedOut && store.page?.problem == nil)
    }

    @Test func aWorkItemThatLeftTheListsStays() async {
        let store = await setup.openStore()
        await select(.work("TEAM-412"), in: store)
        jira.items = jira.items.map { $0.key == "TEAM-412" ? workItem($0.key, .done, $0.summary, by: .mia) : $0 }
        await setup.refresh(store, after: 1)
        #expect(store.work(in: .inProgress) == [] && store.page?.title == "Login screen freezes after a failed Face ID")
        await store.readItem { _ in }
        #expect(store.page?.item?.status.category == .done)
    }

    @Test func aMentionOpensThePageAtItsComment() async {
        let store = await setup.openStore()
        store.selection = .mention("OPS-77")
        #expect(store.page?.url?.absoluteString == "https://mysite.atlassian.net/browse/OPS-77?focusedCommentId=21" && store.page?.focus == "21")
        store.selection = .work("OPS-77")
        #expect(store.page?.url?.absoluteString == "https://mysite.atlassian.net/browse/OPS-77" && store.page?.focus == nil)
    }

    @Test func theCommentsForTheShownPersonStandOut() async {
        let store = await setup.openStore()
        let (forNobody, forMe) = (jira.comments[0], jira.comments[1])
        #expect(!store.isMention(forNobody) && store.isMention(forMe))
        store.show(Tracker.User.ann.person)
        #expect(!store.isMention(forMe) && store.isMention(jiraComment("9", "2026-12-24T10:00:00Z", mentions: [.ann])))
    }

    @Test func anAnswerOfAnotherSiteIsNotShown() async {
        let store = await setup.openStore()
        await select(.work("TEAM-431"), in: store)
        setup.switchLogin(to: .sam, items: [workItem("TEAM-431", .done, "Something else", site: "other.atlassian.net")])
        store.refresh()
        await store.readItem { _ in }
        #expect(store.page?.title == "Crash when saving a draft offline" && store.page?.comments?.count == 2)
        #expect(store.page?.problem == "acli is logged in to other.atlassian.net now")
        // The lists notice the other login, and forget all of it.
        await store.read()
        #expect(store.selection == nil && store.page == nil)
        store.selection = .work("TEAM-431")
        #expect(store.page != nil && store.page?.title == nil && store.page?.comments == nil)
    }

    // MARK: From a reminder

    @Test func aReminderOpensItsWorkItem() async {
        // It is done, and nobody wrote on it, so it is in no list.
        jira.items.append(workItem("TEAM-360", .done, "Rename the app icon"))
        let store = await setup.openStore()
        store.show(Tracker.User.ann.person)
        let subject = ReminderSubject(workItem("TEAM-360", .toDo, "The title of that time"))
        store.show(subject)
        #expect(store.person == nil && store.page?.title == subject.title && store.page?.url == subject.url)
        #expect(store.page?.item == nil && store.page?.comments == nil && store.page?.problem == nil)
        await store.readItem { _ in }
        #expect(store.page?.item?.key == "TEAM-360" && store.page?.title == "Rename the app icon" && store.page?.comments == [])
        store.leave()
        #expect(store.selection == nil)
    }

    /// The window was open before, or it opens now.
    @Test(arguments: [false, true]) func aReminderReadsItsMention(isLoaded: Bool) async {
        var store = await openStoreWithNewMention()
        if !isLoaded { store = setup.makeStore() }
        store.show(ReminderSubject(workItem("TEAM-412")))
        await store.readItem { _ in }
        await store.read()
        await store.readItem { _ in }
        #expect(store.page?.comments?.count == 1 && store.mentions?.first?.id == "TEAM-412" && store.newCount == 0)

        setup.comment("51", on: "TEAM-412", at: "12:25", mentions: [.sam])
        await setup.refresh(store, after: 10)
        await store.readItem { _ in }
        #expect(store.page?.comments?.count == 2 && store.newCount == 1)
    }

    /// From a notification, the browser can open while Tug doesn't know the login.
    @Test(arguments: [false, true]) func whatWasOpenedInTheBrowserIsRead(isLoaded: Bool) async {
        var store = await openStoreWithNewMention()
        if !isLoaded { store = setup.makeStore() }
        store.markAsOpened(.init(site: "other.atlassian.net", key: "TEAM-412"))
        await store.read()
        #expect(store.newCount == 1)
        store.markAsOpened(.init(site: "mysite.atlassian.net", key: "TEAM-412"))
        #expect(store.newCount == 0)

        if !isLoaded { store = setup.makeStore() }
        store.markAsOpened(.init(site: "mysite.atlassian.net", key: "OPS-77"))
        setup.comment("51", on: "OPS-77", at: "12:20", mentions: [.sam])
        jira.now += 60
        await store.read()
        // It stays read after a restart.
        #expect(await setup.openStore().newCount == 0)
    }

    @Test func aWorkItemOfAnotherSiteIsNeverReadHere() async {
        let store = await setup.openStore()
        let subject = ReminderSubject(workItem("TEAM-431", .toDo, "Something else", site: "other.atlassian.net"))
        store.show(subject)
        await store.readItem { _ in }
        #expect(store.page?.item == nil && store.page?.comments == nil && store.page?.title == "Something else" && store.page?.url == subject.url)
        #expect(store.page?.problem == "This work item is on other.atlassian.net, but acli is logged in to mysite.atlassian.net.")
        #expect(!jira.calls.contains("item TEAM-431"))

        // The person switches to its site in Terminal.
        setup.switchLogin(to: .sam, items: [workItem("TEAM-431", .done, "Something else", site: "other.atlassian.net")])
        let before = store.itemTrigger
        await setup.refresh(store)
        #expect(store.itemTrigger != before)
        await store.readItem { _ in }
        #expect(store.page?.item?.url.host() == "other.atlassian.net" && store.page?.problem == nil && store.page?.comments == [])
    }

    @Test func aReminderSaysWhyItsWorkItemCanNotBeRead() async {
        jira.failures["login"] = .failed("No network")
        let store = setup.makeStore()
        store.show(ReminderSubject(workItem("TEAM-99", .toDo, "A deleted one")))
        #expect(store.page?.problem == nil)
        await store.read()
        await store.readItem { _ in }
        #expect(store.page?.title == "A deleted one" && store.page?.problem == "No network")

        jira.failures = [:]
        await setup.refresh(store)
        await store.readItem { _ in }
        #expect(store.page?.title == "A deleted one" && store.page?.item == nil && store.page?.problem == Tracker.Error.notFound.message)
    }

    @Test func aReminderWaitsForTheLogin() async {
        jira.login = nil
        let store = setup.makeStore()
        store.show(ReminderSubject(workItem("TEAM-350", .done)))
        await store.read()
        await store.readItem { _ in }
        #expect(store.setupProblem == .loggedOut && jira.calls("item").isEmpty)
        await store.logIn(to: "mysite.atlassian.net")
        await store.read()
        await store.readItem { _ in }
        #expect(store.page?.item?.key == "TEAM-350")
    }

    // MARK: For an action

    @Test func anActionGetsTheNewestComments() async throws {
        let store = await setup.openStore()
        setup.comment("50", on: "TEAM-431", at: "12:01")
        #expect(try await store.freshComments(of: workItem("TEAM-431")).map(\.id) == ["10", "11", "50"])
    }

    @Test func anActionNeverGetsTheCommentsOfAnotherSite() async {
        let store = await setup.openStore()
        // In Terminal, and Tug didn't notice yet.
        setup.switchLogin(to: .sam)
        await #expect(throws: Tracker.Error.failed("acli is logged in to other.atlassian.net now")) { try await store.freshComments(of: workItem("TEAM-431")) }
        jira.login = nil
        await #expect(throws: Tracker.Error.loggedOut) { try await store.freshComments(of: workItem("TEAM-431")) }
    }

    @Test func anotherPersonAndAClosedWindowEndTheSelection() async {
        let store = await setup.openStore()
        store.selection = .work("TEAM-431")
        store.show(Tracker.User.ann.person)
        #expect(store.selection == nil)
        store.selection = .work("TEAM-388")
        store.leave()
        #expect(store.selection == nil)
    }
}

/// Reads the Jira of the person who is logged in, through the installed `acli`, and changes nothing there:
/// LIVE_JIRA=1 swift test --filter LiveJiraTests
/// A check that fails prints what it compares, and all that the store holds when the store is a part of it. So each one has only numbers
/// and Booleans, and never a text of Jira.
@MainActor @Suite(.timeLimit(.minutes(5))) struct LiveJiraTests {
    nonisolated static let isOn = ProcessInfo.processInfo.environment["LIVE_JIRA"] != nil

    @Test(.enabled(if: isOn)) func myJiraFillsTheWindow() async throws {
        let store = JiraStore(defaults: MemoryDefaults())
        let time = await ContinuousClock().measure { await store.read() }
        let (isSetUp, canReadWork) = (store.setupProblem == nil, store.workProblem == nil)
        let (canReadMentions, person) = (store.mentionsProblem == nil && store.unreadable == nil, store.me)
        #expect(isSetUp && canReadWork)
        #expect(canReadMentions)

        let me = try #require(person)
        let work = (store.work(in: .inProgress) ?? []) + (store.work(in: .toDo) ?? []), mentions = store.mentions ?? []
        print("live:", work.count, "work items and", mentions.count, "with a mention, in", time)
        let areMine = mentions.flatMap(\.comments).allSatisfy { $0.mentions.contains(me.id) }
        #expect(areMine)

        // Someone Else… needs that a full name is enough.
        let isFound = if case .people(let found) = await store.find(me.name) { found.contains { $0.id == me.id } } else { false }
        #expect(isFound)

        guard let first = mentions.first.map({ .mention($0.id) }) ?? work.first.map({ JiraStore.Selection.work($0.key) }) else { return }
        store.selection = first
        await store.readItem { _ in }
        let page = store.page, comments = page?.comments ?? []
        let (isRead, date) = (page?.problem == nil && page?.comments != nil, page?.item?.details?.updatedAt)
        #expect(isRead)
        print("live work item:", comments.count, "comments")
        // Tug reads only the comments of work items that changed. So a new comment must count as a change.
        let updatedAt = try #require(date)
        let isEachBefore = comments.allSatisfy { $0.createdAt <= updatedAt + 60 }
        #expect(isEachBefore)
    }
}
