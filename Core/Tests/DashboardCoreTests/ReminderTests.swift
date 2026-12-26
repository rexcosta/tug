import Foundation
import Testing
@testable import DashboardCore

/// Keeps reminders like macOS does: those that wait, and those that show in Notification Center.
private final class FakeScheduler: ReminderScheduler, @unchecked Sendable {
    struct Refused: LocalizedError { var errorDescription: String? { "no room" } }

    private let lock = NSLock()
    private var waiting: Set<Reminder.ID> = []
    private var showing: Set<Reminder.ID> = []
    private var scheduleCount = 0

    /// Holds a reminder on its way to macOS.
    var beforeScheduling: (@Sendable () async -> Void)?
    var isAllowed = true
    var refuses: @Sendable (Reminder) -> Bool = { _ in false }
    var ids: Set<Reminder.ID> {
        get { lock.withLock { waiting } }
        set { lock.withLock { waiting = newValue } }
    }
    var shown: Set<Reminder.ID> { lock.withLock { showing } }
    var scheduled: Int { lock.withLock { scheduleCount } }

    /// The time of these reminders has come.
    func goOff(_ ids: Set<Reminder.ID>) {
        lock.withLock {
            waiting.subtract(ids)
            showing.formUnion(ids)
        }
    }

    func requestPermission() async -> Bool { isAllowed }
    func schedule(_ reminder: Reminder) async throws {
        await beforeScheduling?()
        if refuses(reminder) { throw Refused() }
        lock.withLock {
            waiting.insert(reminder.id)
            scheduleCount += 1
        }
    }
    func cancel(_ ids: Set<Reminder.ID>) async {
        lock.withLock {
            waiting.subtract(ids)
            showing.subtract(ids)
        }
    }
    func pending() async -> Set<Reminder.ID> { ids }
}

private final class Clock { var now = at("2026-10-23T12:00:00Z") }

private let first = ReminderSubject(pr(1)), second = ReminderSubject(pr(2))
private let soon = at("2026-10-23T13:00:00Z"), later = at("2026-10-24T09:00:00Z")
private let firstSoon = "your-org/app-ios#1@1792760400", firstLater = "your-org/app-ios#1@1792832400", secondLater = "your-org/app-ios#2@1792832400"

@MainActor
@Suite struct UpcomingReminderTests {
    private let scheduler = FakeScheduler()
    private let defaults = MemoryDefaults()
    private let clock = Clock()

    private func makeStore() -> ReminderStore {
        ReminderStore(scheduler: scheduler, defaults: defaults, now: { [clock] in clock.now })
    }

    @Test func aPRAndItsRepositoryHaveTheirOwnReminders() async {
        let store = makeStore()
        await store.set(first, at: later)
        await store.set(ReminderSubject(repo("app-ios"), owner: "your-org"), at: soon)
        #expect(store.upcoming.map(\.subject.name) == ["app-ios", "app-ios #1"])
        #expect(scheduler.ids == ["your-org/app-ios@1792760400", firstLater])
        #expect(store.history.isEmpty)
    }

    @Test func remindersComeBackAtTheNextStart() async {
        await makeStore().set(first, at: soon)
        let next = makeStore()
        #expect(next.upcoming == [Reminder(subject: first, dueAt: soon)])
        #expect(next.upcoming(for: first.id)?.dueAt == soon)
        #expect(next.upcoming(for: second.id) == nil)
    }

    @Test func aReminderSavedBeforeTheHistoryExistedIsKept() {
        let saved = #"[{"dueAt":814453200,"subject":{"owner":"your-org","repo":"app-ios","number":1,"title":"PR 1","url":"https:\/\/github.com\/your-org\/app-ios\/pull\/1"}}]"#
        defaults.set(Data(saved.utf8), forKey: "reminders")
        #expect(makeStore().upcoming == [Reminder(subject: first, dueAt: soon)])
    }

    @Test func aNewTimeReplacesTheOldOne() async {
        let store = makeStore()
        await store.set(first, at: soon)
        await store.set(first, at: later)
        #expect(store.upcoming.map(\.dueAt) == [later])
        #expect(scheduler.ids == [firstLater])
    }

    @Test func aPresetCountsFromNow() async {
        let store = makeStore()
        await store.set(first, .in1Hour)
        #expect(store.upcoming.map(\.dueAt) == [soon])
    }

    @Test func withoutPermissionNothingIsSetAndThePersonIsTold() async {
        scheduler.isAllowed = false
        let store = makeStore()
        await store.set(first, at: soon)
        #expect(store.problem == .notAllowed)
        #expect(store.upcoming.isEmpty)
        #expect(makeStore().upcoming.isEmpty)
        scheduler.isAllowed = true
        await store.set(first, at: soon)
        #expect(store.problem == nil)
        #expect(store.upcoming.count == 1)
    }

    @Test func aReminderThatMacOSRefusesKeepsTheOldOneAndSaysWhy() async {
        let store = makeStore()
        await store.set(first, at: soon)
        scheduler.refuses = { $0.dueAt == later }
        await store.set(first, at: later)
        #expect(store.problem == .failed("no room"))
        #expect(store.upcoming.map(\.dueAt) == [soon])
        #expect(scheduler.ids == [firstSoon])
    }

    @Test func aTimeThatHasPassedIsNotSet() async {
        let store = makeStore()
        await store.set(first, at: clock.now)
        #expect(store.upcoming.isEmpty)
        #expect(store.history.isEmpty)
        #expect(store.problem == .failed("That time has already passed"))
        #expect(scheduler.ids.isEmpty)
    }

    @Test func aDeletedReminderIsGoneForGood() async {
        let store = makeStore()
        await store.set(first, at: soon)
        await store.remove(firstSoon)
        #expect(store.upcoming.isEmpty)
        #expect(scheduler.ids.isEmpty)
        clock.now = later
        #expect(makeStore().history.isEmpty)
    }

    @Test func aReminderRemovedWhileItIsBeingSetDoesNotGoOff() async {
        let store = makeStore()
        let gate = Gate()
        scheduler.beforeScheduling = { await gate.pass() }
        let setting = Task { await store.set(first, at: soon) }
        await gate.waitForArrival()
        let removal = Task { await store.remove(firstSoon) }
        // Long enough for the removal to overtake the reminder, if it could.
        try? await Task.sleep(for: .milliseconds(50))
        await gate.open()
        await setting.value
        await removal.value
        #expect(store.upcoming.isEmpty)
        #expect(scheduler.ids.isEmpty)
    }

    @Test func aStartPutsRightWhatMacOSHas() async {
        let store = makeStore()
        await store.set(first, at: soon)
        await store.set(second, at: later)
        scheduler.ids = ["your-org/app-ios#1", "your-org/app-ios#99@1792832400", secondLater]
        await makeStore().sync()
        #expect(scheduler.ids == [firstSoon, secondLater])
    }

    @Test func aSyncWithNothingToDoSchedulesNothing() async {
        let store = makeStore()
        clock.now = clock.now.addingTimeInterval(0.4)
        await store.set(first, .in1Hour)
        let count = scheduler.scheduled
        await makeStore().sync()
        await store.sync()
        #expect(scheduler.scheduled == count)
    }

    /// macOS drops what is over its limit without an error, and not the latest ones.
    @Test func onlyTheSoonestGoToMacOSAndTheRestFollow() async {
        func ids(_ numbers: ClosedRange<Int>) -> Set<Reminder.ID> { Set(numbers.map { "your-org/app-ios#\($0)@\(1_792_760_400 + $0 * 60)" }) }
        let store = makeStore()
        for number in (1...70).reversed() {
            await store.set(ReminderSubject(pr(number)), at: soon.addingTimeInterval(Double(number) * 60))
        }
        #expect(store.upcoming.count == 70)
        #expect(scheduler.ids == ids(1...64))

        clock.now = soon.addingTimeInterval(3 * 60)
        scheduler.goOff(ids(1...3))
        await store.sync()
        #expect(scheduler.ids == ids(4...67))
    }
}

@MainActor
@Suite struct ReminderHistoryTests {
    private let scheduler = FakeScheduler()
    private let defaults = MemoryDefaults()
    private let clock = Clock()

    private func makeStore() -> ReminderStore {
        ReminderStore(scheduler: scheduler, defaults: defaults, now: { [clock] in clock.now })
    }

    /// PR 1 went off at `soon`, then PR 2 at `later`, and it is a minute after that.
    private func storeWithHistory() async -> ReminderStore {
        let store = makeStore()
        await store.set(first, at: soon)
        await store.set(second, at: later)
        clock.now = later.addingTimeInterval(60)
        scheduler.goOff([firstSoon, secondLater])
        await store.sync()
        return store
    }

    @Test func aReminderThatWentOffIsUnreadAndTheNewestComesFirst() async {
        let store = await storeWithHistory()
        #expect(store.upcoming.isEmpty)
        #expect(store.history.map(\.id) == [secondLater, firstSoon])
        #expect(store.unreadCount == 2)
        #expect(store.unread(for: first.id)?.id == firstSoon)
        #expect(store.upcoming(for: first.id) == nil)
    }

    @Test func aReminderThatWentOffWhileTheAppWasClosedIsUnreadToo() async {
        await makeStore().set(first, at: soon)
        clock.now = later
        #expect(makeStore().unreadCount == 1)
    }

    @Test func aReminderMovesToTheHistoryByItselfWhenItsTimeComes() async {
        let store = ReminderStore(scheduler: scheduler, defaults: defaults)
        // In whole seconds, as the store keeps it.
        let due = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down) + 2)
        await store.set(first, at: due)
        // On a busy Mac, it can be time already.
        #expect(store.upcoming.count == 1 || .now >= due)
        await until { !store.history.isEmpty }
        #expect(store.unreadCount == 1)
        #expect(store.upcoming.isEmpty)
    }

    /// The app's own check runs in the same second, and macOS may be a moment later.
    @Test func aReminderThatIsJustDueIsNotTakenBackBeforeItShows() async {
        let store = makeStore()
        await store.set(first, at: soon)
        clock.now = soon
        await store.sync()
        #expect(store.unreadCount == 1)
        #expect(scheduler.ids == [firstSoon])
    }

    @Test func enteringTheHistoryReadsItAndTellsWhatWasNew() async {
        let store = await storeWithHistory()
        await store.setRead(true, firstSoon)
        #expect(await store.enterHistory() == [secondLater])
        #expect(store.unreadCount == 0)
        #expect(store.history.count == 2)
        #expect(await store.enterHistory() == [])
        #expect(makeStore().unreadCount == 0)
    }

    @Test func enteringTheHistoryDoesNotReadWhatHasYetToComeUp() async {
        let store = makeStore()
        await store.set(first, at: soon)
        #expect(await store.enterHistory() == [])
        clock.now = later
        await store.sync()
        #expect(store.unreadCount == 1)
    }

    @Test func readRemindersLeaveNotificationCenter() async {
        let store = await storeWithHistory()
        await store.setRead(true, firstSoon)
        #expect(scheduler.shown == [secondLater])
        _ = await store.enterHistory()
        #expect(scheduler.shown.isEmpty)
    }

    @Test func aReminderMarkedAsUnreadStaysThatUntilTheHistoryIsEnteredAgain() async {
        let store = await storeWithHistory()
        _ = await store.enterHistory()
        await store.setRead(false, firstSoon)
        #expect(store.unreadCount == 1)
        #expect(makeStore().unread(for: first.id)?.id == firstSoon)
        #expect(await store.enterHistory() == [firstSoon])
    }

    @Test func remindingAgainMovesTheEntryBack() async {
        let store = await storeWithHistory()
        await store.set(first, .in1Hour, replacing: firstSoon)
        #expect(store.history.map(\.id) == [secondLater])
        #expect(store.upcoming.map(\.dueAt) == [at("2026-10-24T10:01:00Z")])
        #expect(store.upcoming.map(\.isRead) == [false])
        #expect(scheduler.shown == [secondLater])
    }

    @Test func aSnoozeIsOneHourFromNow() async {
        let store = await storeWithHistory()
        await store.snooze(secondLater)
        #expect(store.upcoming.map(\.dueAt) == [at("2026-10-24T10:01:00Z")])
        #expect(store.history.map(\.id) == [firstSoon])
    }

    @Test func snoozingAReminderThatIsGoneDoesNotBringItBack() async {
        let store = makeStore()
        await store.snooze(firstSoon)
        #expect(store.upcoming.isEmpty)
        #expect(scheduler.ids.isEmpty)
    }

    @Test func anEntryStaysInTheHistoryIfItCannotBeSetAgain() async {
        let store = await storeWithHistory()
        scheduler.isAllowed = false
        await store.set(first, .in1Hour, replacing: firstSoon)
        #expect(store.history.count == 2)
        scheduler.isAllowed = true
        scheduler.refuses = { _ in true }
        await store.set(first, .in1Hour, replacing: firstSoon)
        #expect(store.history.map(\.id) == [secondLater, firstSoon])
        #expect(store.upcoming.isEmpty)
    }

    @Test func aNewReminderFromThePRKeepsItsHistory() async {
        let store = await storeWithHistory()
        await store.set(first, .in1Hour)
        #expect(store.history.map(\.id) == [secondLater, firstSoon])
        #expect(store.upcoming.map(\.subject) == [first])
    }

    @Test func clearingTheHistoryKeepsWhatHasYetToComeUp() async {
        let store = await storeWithHistory()
        await store.set(first, .in1Hour)
        await store.clearHistory()
        #expect(store.history.isEmpty)
        #expect(store.unreadCount == 0)
        #expect(store.upcoming.count == 1)
        #expect(scheduler.shown.isEmpty)
        #expect(scheduler.ids.count == 1)
        #expect(makeStore().history.isEmpty)
    }

    @Test func theHistoryGoesBack90Days() async {
        let store = await storeWithHistory()
        clock.now = soon.addingTimeInterval(90 * 86_400)
        await store.sync()
        #expect(store.history.map(\.id) == [secondLater, firstSoon])
        clock.now = soon.addingTimeInterval(90 * 86_400 + 1)
        #expect(makeStore().history.map(\.id) == [secondLater])
        await store.sync()
        #expect(store.history.map(\.id) == [secondLater])
        #expect(scheduler.shown == [secondLater])
    }
}

@MainActor
@Suite struct NoteReminderTests {
    private let scheduler = FakeScheduler()
    private let defaults = MemoryDefaults()
    private let clock = Clock()
    private let note = ReminderSubject(note: UUID(), title: "Release checklist")

    private func makeStore() -> ReminderStore {
        ReminderStore(scheduler: scheduler, defaults: defaults, now: { [clock] in clock.now })
    }

    @Test func aNoteHasAnIDThatNoPROrRepositoryCanHave() throws {
        let id = try #require(note.note)
        #expect(note.id == "note:\(id.uuidString)" && note.id == ReminderSubject.id(ofNote: id))
        #expect(note.name == "Release checklist" && note.url == nil)
    }

    @Test func aNoteReminderComesBackAtTheNextStart() async {
        await makeStore().set(note, at: soon)
        #expect(makeStore().upcoming.map(\.subject) == [note])
    }

    @Test func removingASubjectTakesItsRemindersFromEverywhere() async {
        let store = makeStore()
        await store.set(note, at: soon)
        clock.now = soon.addingTimeInterval(60)
        scheduler.goOff([Reminder(subject: note, dueAt: soon).id])
        await store.sync()
        await store.set(note, at: later)
        await store.set(first, at: later)
        await store.removeAll(of: [note.id])
        #expect(store.upcoming.map(\.subject) == [first] && store.history.isEmpty)
        #expect(scheduler.ids == [firstLater] && scheduler.shown.isEmpty)
    }

    @Test func aProblemNamesItsSubject() async {
        scheduler.isAllowed = false
        let store = makeStore()
        await store.set(note, at: soon)
        #expect(store.problem == .notAllowed && store.problemSubject == note)
    }
}

/// The sheet and the messages of a reminder show only in the window of its subject, which may be closed.
@MainActor @Suite struct ReminderWindowTests {
    private final class Windows { var opened: [ReminderSubject] = [] }

    private let scheduler = FakeScheduler()
    private let windows = Windows()
    private let store: ReminderStore

    init() {
        let clock = Clock()
        store = ReminderStore(scheduler: scheduler, defaults: MemoryDefaults(), now: { clock.now }, showWindow: { [windows] in windows.opened.append($0) })
    }

    @Test func aReminderThatCannotBeSetOpensTheWindow() async {
        await store.set(first, .in1Hour)
        #expect(windows.opened.isEmpty)
        scheduler.isAllowed = false
        await store.set(second, .in1Hour)
        #expect(store.problem == .notAllowed && windows.opened == [second])
    }

    @Test func aSnoozeThatFailsOpensTheWindow() async {
        await store.set(first, at: soon)
        scheduler.isAllowed = false
        await store.snooze(firstSoon)
        #expect(windows.opened == [first])
    }

    @Test func snoozingAReminderThatIsGoneOpensNoWindow() async {
        store.problem = .notAllowed
        await store.snooze(firstSoon)
        #expect(windows.opened.isEmpty)
    }

    @Test func aTimeOfTheirOwnIsAskedInTheWindow() {
        store.customize(first, replacing: secondLater)
        #expect(store.customizing?.subject == first && store.customizing?.replacing == secondLater)
        #expect(windows.opened == [first])
    }

    /// It runs by itself every 5 minutes, and nobody asked for it.
    @Test func aSyncOpensNoWindow() async {
        await store.set(first, at: soon)
        scheduler.ids = []
        scheduler.refuses = { _ in true }
        await store.sync()
        #expect(store.problem == nil && windows.opened.isEmpty)
    }
}

@MainActor @Suite struct NewsReminderTests {
    private let item = NewsItem(id: .init(feed: feedURL, item: "7"), source: "Example", title: "Item 7", page: URL(string: "https://example.com/7")!, date: nil, text: "")

    @Test func aNewsItemHasAnIDThatNothingElseCanHave() {
        let subject = ReminderSubject(item)
        #expect(subject.id == "news:https://example.com/feed 7" && subject.id == ReminderSubject.id(ofNews: item.id))
        #expect(subject.name == "Item 7" && subject.url == item.page && subject.news?.id == item.id && subject.news?.source == "Example")
    }

    @Test func eachSubjectKnowsItsKind() {
        let note = UUID(), news = ReminderSubject(item)
        #expect(ReminderSubject(note: note, title: "a").kind == .note(note) && news.kind == .news(news.news!))
        #expect(first.kind == .pullRequest && ReminderSubject(repo("app-ios"), owner: "your-org").kind == .repository)
    }

    @Test func aNoteHasTheTitleAndTheLink() {
        #expect(item.noteText == "Item 7\nhttps://example.com/7")
    }

    @Test func aNewsReminderComesBackAtTheNextStart() async {
        let defaults = MemoryDefaults(), clock = Clock(), news = ReminderSubject(item)
        func makeStore() -> ReminderStore { ReminderStore(scheduler: FakeScheduler(), defaults: defaults, now: { clock.now }) }
        await makeStore().set(news, at: soon)
        #expect(makeStore().upcoming.map(\.subject) == [news])
    }
}

@MainActor @Suite struct JiraReminderTests {
    private let item = workItem()
    private let defaults = MemoryDefaults()
    private let clock = Clock()

    private func makeStore() -> ReminderStore {
        ReminderStore(scheduler: FakeScheduler(), defaults: defaults, now: { [clock] in clock.now })
    }

    @Test func aWorkItemHasAnIDThatNothingElseCanHave() {
        let subject = ReminderSubject(item)
        #expect(subject.id == "jira:mysite.atlassian.net/TEAM-431" && subject.id == ReminderSubject.id(ofJira: item) && subject.name == "TEAM-431")
        #expect(subject.title == "Crash when saving a draft offline" && subject.url?.absoluteString == "https://mysite.atlassian.net/browse/TEAM-431")
        #expect(subject.kind == .jira(.init(site: "mysite.atlassian.net", key: "TEAM-431")))
        #expect(ReminderSubject(workItem(site: "Other.atlassian.net")).id == "jira:other.atlassian.net/TEAM-431")
    }

    @Test func aWorkItemReminderComesBackAtTheNextStart() async {
        await makeStore().set(ReminderSubject(item), at: soon)
        #expect(makeStore().upcoming.map(\.subject) == [ReminderSubject(item)])
    }

    @Test func remindersFromBeforeJiraStillLoad() {
        let note = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
        let saved = """
        [{"dueAt":814453200,"isRead":false,"subject":{"owner":"your-org","repo":"app-ios","number":12,"title":"PR 12"}},
         {"dueAt":814453300,"isRead":false,"subject":{"owner":"","repo":"","title":"Release checklist","note":"\(note)"}},
         {"dueAt":814453400,"isRead":false,"subject":{"owner":"","repo":"","title":"Item 1","news":{"feed":"https://example.com/feed","item":"1","source":"Example"}}}]
        """
        defaults.set(Data(saved.utf8), forKey: "reminders")
        #expect(makeStore().upcoming.map(\.subject.id) == ["your-org/app-ios#12", "note:\(note)", "news:https://example.com/feed 1"])
    }

    @Test func aNoteHasTheKeyTheTitleAndTheLink() {
        #expect(item.noteText == "TEAM-431 Crash when saving a draft offline\nhttps://mysite.atlassian.net/browse/TEAM-431")
    }
}
