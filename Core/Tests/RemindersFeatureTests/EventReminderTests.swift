import Foundation
import Shared
import Testing
import TestSupport
@testable import RemindersFeature

/// It is 10 January 2027, 12:00 in Lisbon. The event is on the 14th, from 16:00 to 16:30.
@MainActor @Suite struct EventReminderTests {
    private let scheduler = FakeScheduler(), storage = MemoryStorage(), clock = Clock()
    private let event = ReminderSubject.event()
    private let tenMinutes = ReminderRule(10, .minutes, .before), dayBefore = ReminderRule(1, .days, .before)
    private let monthAfter = ReminderRule(1, .months, .after)

    init() { clock.now = at("2027-01-10T12:00:00Z") }

    private func makeStore() -> ReminderStore {
        ReminderStore(scheduler: scheduler, storage: storage, now: { [clock] in clock.now }, calendar: { calendar() })
    }

    private func storeWithAll() async -> ReminderStore {
        let store = makeStore()
        await store.add([tenMinutes, dayBefore, monthAfter], to: event)
        return store
    }

    /// The one with this rule.
    private func id(_ rule: ReminderRule, in store: ReminderStore) -> Reminder.ID { store.all.first { $0.rule == rule }?.id ?? "none" }

    @Test func anEventHasSeveral() async {
        let store = await storeWithAll()
        #expect(store.upcoming.map(\.dueAt) == [at("2027-01-13T16:00:00Z"), at("2027-01-14T15:50:00Z"), at("2027-02-14T09:00:00Z")])
        #expect(store.upcoming.map(\.rule) == [dayBefore, tenMinutes, monthAfter] && !store.upcoming.contains(where: \.isOffRule))
        #expect(scheduler.ids == Set(store.upcoming.map(\.id)) && scheduler.ids.count == 3 && store.problem == nil)
        #expect(makeStore().upcoming == store.upcoming)
    }

    /// Their notifications would have one ID. The last one that the person chose counts, also for the text.
    @Test func twoForOneMomentAreOne() async {
        let store = makeStore(), hours = ReminderRule(24, .hours, .before)
        await store.add([dayBefore, hours], to: event)
        #expect(store.upcoming.map(\.rule) == [hours] && scheduler.texts.values.map(\.body) == ["Starts in 24 hours, at 16:00"])
        await store.add([dayBefore], to: event)
        #expect(store.upcoming.map(\.rule) == [dayBefore] && scheduler.ids == Set(store.upcoming.map(\.id)))
        #expect(scheduler.texts.values.map(\.body) == ["Starts on 14 January at 16:00"])
    }

    @Test func aChangeTakesThePlaceOfOne() async {
        let store = await storeWithAll(), weekAfter = ReminderRule(1, .weeks, .after)
        await store.add([weekAfter], to: event, replacing: id(dayBefore, in: store))
        #expect(store.upcoming.map(\.rule) == [tenMinutes, weekAfter, monthAfter] && scheduler.ids == Set(store.upcoming.map(\.id)))
    }

    /// Choosing what it has already must not take it away from macOS.
    @Test func theSameRuleAgainChangesNothing() async {
        let store = await storeWithAll(), before = store.upcoming
        await store.add([dayBefore], to: event, replacing: id(dayBefore, in: store))
        #expect(store.upcoming == before && scheduler.ids == Set(before.map(\.id)))
    }

    @Test func deletingOneKeepsTheOthers() async {
        let store = await storeWithAll()
        await store.remove(id(tenMinutes, in: store))
        #expect(store.upcoming.map(\.rule) == [dayBefore, monthAfter] && scheduler.ids == Set(store.upcoming.map(\.id)))
    }

    @Test func oneThatMacOSRefusesSaysWhy() async {
        scheduler.refuses = { $0.rule?.unit == .minutes }
        let store = await storeWithAll()
        #expect(store.upcoming.map(\.rule) == [dayBefore, monthAfter] && scheduler.ids == Set(store.upcoming.map(\.id)))
        #expect(store.problem == .failed("no room") && store.problemSubject == event)
    }

    @Test func aChangeThatMacOSRefusesKeepsTheOldOne() async {
        let store = await storeWithAll(), before = store.upcoming
        scheduler.refuses = { $0.rule?.unit == .weeks }
        await store.add([ReminderRule(1, .weeks, .after)], to: event, replacing: id(dayBefore, in: store))
        #expect(store.upcoming == before && scheduler.ids == Set(before.map(\.id)) && store.problem == .failed("no room"))
    }

    @Test func aRuleThatIsOverIsNotSet() async {
        let store = makeStore(), weekBefore = ReminderRule(1, .weeks, .before)
        await store.add([weekBefore], to: event)
        #expect(store.all.isEmpty && scheduler.ids.isEmpty && store.problem == .failed("That time has already passed"))
        await store.add([weekBefore, dayBefore], to: event)
        #expect(store.all.map(\.rule) == [dayBefore] && store.problem == .failed("That time has already passed"))
    }

    @Test func withoutPermissionNothingIsSet() async {
        scheduler.isAllowed = false
        let store = await storeWithAll()
        #expect(store.all.isEmpty && store.problem == .notAllowed && store.problemSubject == event)
    }

    /// When the event moves later on, its rule counts again.
    @Test func puttingItOffKeepsTheRule() async throws {
        let store = await storeWithAll()
        clock.now = at("2027-01-14T15:50:30Z")
        scheduler.goOff([id(dayBefore, in: store), id(tenMinutes, in: store)])
        await store.sync()
        await store.snooze(id(tenMinutes, in: store))
        #expect(store.upcoming.map(\.dueAt) == [at("2027-01-14T16:50:30Z"), at("2027-02-14T09:00:00Z")])
        #expect(store.upcoming.map(\.rule) == [tenMinutes, monthAfter] && store.upcoming.map(\.isOffRule) == [true, false])
        #expect(store.history.map(\.rule) == [dayBefore] && scheduler.ids == Set(store.upcoming.map(\.id)))
        #expect(scheduler.shown == [id(dayBefore, in: store)])

        await store.set(event, .in3Hours, replacing: id(dayBefore, in: store))
        #expect(store.upcoming.map(\.rule) == [tenMinutes, dayBefore, monthAfter] && store.history.isEmpty)
        #expect(store.upcoming.map(\.isOffRule) == [true, true, false] && scheduler.shown.isEmpty)
    }

    /// `checkAgainAtNextReminder` must not wait for one that has stopped, or it would run without a pause.
    @Test func aStoppedOneDoesNotComeAndStaysInUpcoming() async {
        let stopped = Reminder(subject: event, dueAt: at("2027-01-14T15:50:00Z"), rule: tenMinutes, stoppedAt: clock.now)
        storage.save(["reminders": [stopped]], to: "reminders.json")
        let store = makeStore()
        scheduler.ids = [stopped.id]
        await store.sync()
        #expect(store.upcoming == [stopped] && scheduler.ids.isEmpty)

        clock.now = at("2027-01-14T18:00:00Z")
        await store.clearHistory()
        let asked = scheduler.asked
        await store.sync()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(scheduler.asked == asked + 1 && scheduler.ids.isEmpty)
        #expect(store.upcoming == [stopped] && store.history.isEmpty && store.unreadCount == 0 && store.unread(for: event.id) == nil)
    }
}
