import Foundation
import Shared
import Testing
import TestSupport
@testable import RemindersFeature

/// Keeps reminders like macOS does: those that wait, and those that show in Notification Center.
final class FakeScheduler: ReminderScheduler, @unchecked Sendable {
    struct Refused: LocalizedError { var errorDescription: String? { "no room" } }

    private let lock = NSLock()
    private var waiting: Set<Reminder.ID> = []
    private var showing: Set<Reminder.ID> = []
    private var scheduleCount = 0
    private var askCount = 0
    private var contents: [Reminder.ID: (title: String, body: String)] = [:]

    /// Holds a reminder on its way to macOS.
    var beforeScheduling: (@Sendable () async -> Void)?
    var isAllowed = true
    /// How this Mac counts the days, and its time zone.
    var calendar = TestSupport.calendar()
    var refuses: @Sendable (Reminder) -> Bool = { _ in false }
    var ids: Set<Reminder.ID> {
        get { lock.withLock { waiting } }
        set { lock.withLock { waiting = newValue } }
    }
    var shown: Set<Reminder.ID> { lock.withLock { showing } }
    var scheduled: Int { lock.withLock { scheduleCount } }
    /// What those that wait will say.
    var texts: [Reminder.ID: (title: String, body: String)] { lock.withLock { contents.filter { waiting.contains($0.key) } } }
    /// How often Tug asked which ones wait.
    var asked: Int { lock.withLock { askCount } }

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
        let content = try NotificationScheduler.request(for: reminder, in: calendar).content
        lock.withLock {
            waiting.insert(reminder.id)
            contents[reminder.id] = (content.title, content.body)
            scheduleCount += 1
        }
    }
    func cancel(_ ids: Set<Reminder.ID>) async {
        lock.withLock {
            waiting.subtract(ids)
            showing.subtract(ids)
        }
    }
    func pending() async -> Set<Reminder.ID> {
        lock.withLock { askCount += 1 }
        return ids
    }
}

final class Clock { var now = at("2026-10-23T12:00:00Z") }

private let first = ReminderSubject.pr(1), second = ReminderSubject.pr(2)
private let soon = at("2026-10-23T13:00:00Z"), later = at("2026-10-24T09:00:00Z")
private let firstSoon = "your-org/app-ios#1@1792760400", firstLater = "your-org/app-ios#1@1792832400", secondLater = "your-org/app-ios#2@1792832400"

@MainActor
@Suite struct UpcomingReminderTests {
    private let scheduler = FakeScheduler()
    private let storage = MemoryStorage()
    private let clock = Clock()

    private func makeStore() -> ReminderStore {
        ReminderStore(scheduler: scheduler, storage: storage, now: { [clock] in clock.now })
    }

    @Test func aPRAndItsRepositoryHaveTheirOwnReminders() async {
        let store = makeStore()
        await store.set(first, at: later)
        await store.set(.repository, at: soon)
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
            await store.set(.pr(number), at: soon.addingTimeInterval(Double(number) * 60))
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
    private let storage = MemoryStorage()
    private let clock = Clock()

    private func makeStore() -> ReminderStore {
        ReminderStore(scheduler: scheduler, storage: storage, now: { [clock] in clock.now })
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
        let store = ReminderStore(scheduler: scheduler, storage: storage)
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

    /// As after going back to an older version of the data.
    @Test func remindersThatPassedMeanwhileDoNotRingAtOnce() async {
        let store = makeStore()
        await store.set(first, at: soon)
        await store.set(second, at: later)
        // macOS doesn't have those of the older version, and still has one that isn't in it.
        scheduler.ids = ["gone"]
        clock.now = later.addingTimeInterval(3600)
        let next = makeStore()
        let before = scheduler.scheduled
        await next.sync()
        #expect(scheduler.scheduled == before && scheduler.ids.isEmpty)
        #expect(next.history.count == 2 && next.upcoming.isEmpty)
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
    private let storage = MemoryStorage()
    private let clock = Clock()
    private let note = ReminderSubject(note: UUID(), title: "Release checklist")

    private func makeStore() -> ReminderStore {
        ReminderStore(scheduler: scheduler, storage: storage, now: { [clock] in clock.now })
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

    /// As for an event with another title. The one that went off must not ring again.
    @Test func aNewTitleGoesToTheRemindersOfTheNote() async throws {
        let store = makeStore(), id = try #require(note.note), other = ReminderSubject(note: UUID(), title: "Shopping")
        await store.set(note, at: soon)
        let old = try #require(store.all.first).id
        clock.now = soon.addingTimeInterval(60)
        scheduler.goOff([old])
        await store.sync()
        for subject in [note, other, first] { await store.set(subject, at: later) }
        let scheduled = scheduler.scheduled

        await store.rename { $0 == id ? "Release 2.0" : nil }
        #expect(store.history.map(\.subject.name) == ["Release 2.0"])
        #expect(Set(store.upcoming.map(\.subject.name)) == ["Release 2.0", "Shopping", "app-ios #1"])
        #expect(scheduler.texts.values.map(\.title).sorted() == ["Look at Release 2.0", "Look at Shopping", "Look at app-ios #1"])
        #expect(scheduler.scheduled == scheduled + 1 && scheduler.shown == [old] && makeStore().all == store.all)
        // And one that is put off after that.
        await store.snooze(old)
        let again = try #require(store.upcoming(for: note.id))
        #expect(again.subject.name == "Release 2.0" && again.dueAt == clock.now.addingTimeInterval(3600))
    }

    /// A note is saved after each pause while the person types, and mostly its title stays.
    @Test func aNoteWithTheSameTitleChangesNothing() async throws {
        let store = makeStore(), id = try #require(note.note)
        await store.set(note, at: later)
        let untouched = Data("untouched".utf8), scheduled = scheduler.scheduled, asked = scheduler.asked
        storage.write(untouched, to: "reminders.json")
        clock.now += 1
        await confirmation("what shows reminders is drawn again", expectedCount: 0) { changed in
            withObservationTracking { _ = (store.upcoming, store.history) } onChange: { changed() }
            await store.rename { $0 == id ? "Release checklist" : nil }
        }
        #expect(storage.files["reminders.json"] == untouched && scheduler.scheduled == scheduled && scheduler.asked == asked)
    }

    /// Tug can quit before macOS has the new title.
    @Test func aStartGivesMacOSTheTitleAgain() async {
        let store = makeStore()
        await store.set(note, at: later)
        scheduler.refuses = { _ in true }
        await store.rename { _ in "Release 2.0" }
        #expect(makeStore().upcoming.map(\.subject.name) == ["Release 2.0"])
        #expect(scheduler.texts.values.map(\.title) == ["Look at Release checklist"])
        scheduler.refuses = { _ in false }
        await makeStore().sync()
        #expect(scheduler.texts.values.map(\.title) == ["Look at Release 2.0"])
    }

    /// An older Tug didn't do that at each save, and people can change the files while Tug is closed. After that only a save counts: a note is called
    /// "New Note" while it has no text.
    @Test func aStartFollowsTheTitlesOfNotes() async {
        await makeStore().set(note, at: later)
        let next = makeStore(), asked = scheduler.asked
        let following = Task { await next.keepSynced(every: .milliseconds(1)) { _ in scheduler.scheduled > 1 ? "New Note" : "Release 2.0" } }
        await until { scheduler.asked > asked + 5 }
        following.cancel()
        #expect(scheduler.texts.values.map(\.title) == ["Look at Release 2.0"] && makeStore().upcoming.map(\.subject.name) == ["Release 2.0"])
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
        store = ReminderStore(scheduler: scheduler, storage: MemoryStorage(), now: { clock.now }, showWindow: { [windows] in windows.opened.append($0) })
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
    @Test func aNewsReminderComesBackAtTheNextStart() async {
        let storage = MemoryStorage(), clock = Clock(), news = ReminderSubject.newsItem
        func makeStore() -> ReminderStore { ReminderStore(scheduler: FakeScheduler(), storage: storage, now: { clock.now }) }
        await makeStore().set(news, at: soon)
        #expect(makeStore().upcoming.map(\.subject) == [news])
    }
}

@MainActor @Suite struct JiraReminderTests {
    private let storage = MemoryStorage()
    private let clock = Clock()

    private func makeStore() -> ReminderStore {
        ReminderStore(scheduler: FakeScheduler(), storage: storage, now: { [clock] in clock.now })
    }

    @Test func aWorkItemReminderComesBackAtTheNextStart() async {
        await makeStore().set(.workItem, at: soon)
        #expect(makeStore().upcoming.map(\.subject) == [.workItem])
    }
}
