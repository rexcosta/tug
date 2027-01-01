import Foundation
import Shared
import Testing
import TestSupport
@testable import RemindersFeature

private let minutesBefore = ReminderRule(10, .minutes, .before), hourBefore = ReminderRule(1, .hours, .before), dayBefore = ReminderRule(1, .days, .before)
private let weekBefore = ReminderRule(1, .weeks, .before), monthAfter = ReminderRule(1, .months, .after), start = ReminderRule(0, .minutes, .before)

/// It is 10 January 2027, 12:00 in Lisbon. The event is on the 14th, from 16:00 to 16:30.
@Suite struct EventChangeTests {
    private let now = at("2027-01-10T12:00:00Z")
    private let toCome = Reminder(subject: .macEvent(), dueAt: at("2027-01-13T16:00:00Z"), rule: dayBefore)
    private let wentOff = Reminder(subject: .macEvent(), dueAt: at("2027-01-07T16:00:00Z"), isRead: true, rule: weekBefore)
    private let putOff = Reminder(subject: .macEvent(), dueAt: at("2027-01-10T13:00:00Z"), rule: weekBefore, isOffRule: true)
    private let late = Reminder(subject: .macEvent(), dueAt: at("2027-02-14T09:00:00Z"), rule: monthAfter)
    private var all: [Reminder] { [toCome, wentOff, putOff, late] }

    /// The event on this day in January, and from this hour on for 30 minutes.
    private func event(_ day: Int, _ hour: Int = 16) -> ReminderSubject {
        let start = at(String(format: "2027-01-%02dT%02d:00:00Z", day, hour))
        return .macEvent(.moments(start, to: start.addingTimeInterval(1800)))
    }
    private func wholeDay(_ text: String) -> ReminderSubject { .macEvent(days(text)) }

    private func after(_ fate: EventFate, _ reminder: Reminder, at time: String? = nil, in zone: String = "Europe/Lisbon") -> Reminder? {
        reminder.after(fate, at: time.map(at) ?? now, in: calendar(in: zone))
    }

    // MARK: It is there

    @Test func withoutAChangeAllStay() {
        #expect(all.map { after(.found(.macEvent()), $0) } == all)
    }

    @Test func aLaterEventTakesItsRemindersAlong() {
        let moved = event(20)
        #expect(after(.found(moved), toCome) == Reminder(subject: moved, dueAt: at("2027-01-19T16:00:00Z"), rule: dayBefore))
        #expect(after(.found(moved), late) == Reminder(subject: moved, dueAt: at("2027-02-20T09:00:00Z"), rule: monthAfter))
        // One that went off comes again, and one that was put off has its rule back.
        let again = Reminder(subject: moved, dueAt: at("2027-01-13T16:00:00Z"), rule: weekBefore)
        #expect(after(.found(moved), wentOff) == again && after(.found(moved), putOff) == again)
    }

    /// One week before the 15th is over too.
    @Test func whatIsOverStaysThatWay() {
        let moved = event(15)
        #expect(after(.found(moved), toCome) == Reminder(subject: moved, dueAt: at("2027-01-14T16:00:00Z"), rule: dayBefore))
        #expect(after(.found(moved), wentOff) == Reminder(subject: moved, dueAt: wentOff.dueAt, isRead: true, rule: weekBefore))
        #expect(after(.found(moved), putOff) == Reminder(subject: moved, dueAt: putOff.dueAt, rule: weekBefore, isOffRule: true))
    }

    @Test func anEventThatComesCloserRingsAtOnce() {
        let moved = event(10, 18)
        #expect(after(.found(moved), toCome) == Reminder(subject: moved, dueAt: at("2027-01-10T12:00:05Z"), rule: dayBefore, isOffRule: true))
    }

    /// It is too late to remind of it.
    @Test func anEventThatHasStartedDoesNotRing() {
        let moved = event(10, 11)
        #expect(after(.found(moved), toCome) == Reminder(subject: moved, dueAt: now, rule: dayBefore, isOffRule: true))
    }

    @Test func anotherTitleChangesNothingElse() {
        let named = ReminderSubject.macEvent(title: "Dentist, new address")
        for reminder in all {
            var expected = reminder
            expected.subject = named
            #expect(after(.found(named), reminder) == expected)
        }
    }

    /// Tug asks again at each reading.
    @Test func theSameAnswerTwiceChangesNothingMore() {
        for moved in [event(20), event(15), event(10, 18), event(10, 11)] {
            let once = all.map { after(.found(moved), $0) }
            #expect(once.map { $0.flatMap { after(.found(moved), $0) } } == once)
        }
    }

    // MARK: It is missing

    @Test func aMissingEventStopsWhatIsToCome() throws {
        for reminder in [toCome, putOff, late] {
            var expected = reminder
            expected.stoppedAt = now
            #expect(after(.missing, reminder) == expected)
            // Two hours later, it is still the first time that counts.
            #expect(after(.missing, expected, at: "2027-01-10T14:00:00Z") == expected)
        }
        #expect(after(.missing, wentOff) == wentOff)
    }

    @Test func anEventThatIsBackHasItsRemindersAgain() throws {
        for reminder in [toCome, late] {
            let stopped = try #require(after(.missing, reminder))
            #expect(after(.found(.macEvent()), stopped, at: "2027-01-10T14:00:00Z") == reminder)
        }
        let stoppedToo = try #require(after(.missing, putOff))
        #expect(after(.found(.macEvent()), stoppedToo, at: "2027-01-10T12:30:00Z") == putOff)
        // Its time is over by then.
        let stopped = try #require(after(.missing, toCome))
        let atOnce = Reminder(subject: .macEvent(), dueAt: at("2027-01-14T10:00:05Z"), rule: dayBefore, isOffRule: true)
        #expect(after(.found(.macEvent()), stopped, at: "2027-01-14T10:00:00Z") == atOnce)
        #expect(after(.found(event(20)), stopped)?.dueAt == at("2027-01-19T16:00:00Z") && after(.found(event(20)), stopped)?.stoppedAt == nil)
    }

    /// An account that syncs again looks for some minutes as if all its events were deleted. The Mac can fall asleep in these minutes, and wake up
    /// long after the start. So the hour begins with the first look after it.
    @Test func aMissingEventHasAnHour() throws {
        for reminder in [toCome, late] {
            let stopped = try #require(after(.missing, reminder, at: "2027-01-13T15:50:00Z"))
            #expect(stopped.stoppedAt == at("2027-01-13T15:50:00Z") && after(.missing, stopped, at: "2027-01-14T15:59:59Z") == stopped)
            let awake = try #require(after(.missing, stopped, at: "2027-01-14T18:00:00Z"))
            #expect(awake.stoppedAt == at("2027-01-14T18:00:00Z") && after(.missing, awake, at: "2027-01-14T18:59:59Z") == awake)
            #expect(after(.missing, awake, at: "2027-01-14T19:00:00Z") == nil)
        }
        let awake = try #require(after(.missing, late).flatMap { after(.missing, $0, at: "2027-01-14T18:00:00Z") })
        #expect(after(.found(.macEvent()), awake, at: "2027-01-14T18:03:00Z") == late)
    }

    /// Accounts can drop old events, and the reminder has all that it needs.
    @Test func anEventThatGoesAfterItsStartChangesNothing() {
        #expect(after(.missing, late, at: "2027-01-14T18:00:00Z") == late)
    }

    @Test func withoutAnAnswerNothingChanges() throws {
        let stopped = try #require(after(.missing, toCome))
        #expect((all + [stopped]).map { after(.unknown, $0, at: "2027-01-20T12:00:00Z") } == all + [stopped])
    }

    // MARK: Whole days, and other time zones

    /// The day decides, and not a moment: a whole day has not moved when the Mac has.
    @Test func nineStaysNineInAnotherTimeZone() {
        let onTheDay = Reminder(subject: wholeDay("2027-01-14"), dueAt: at("2027-01-14T09:00:00Z"), rule: start), found = EventFate.found(onTheDay.subject)
        #expect(after(found, onTheDay, in: "America/New_York")?.dueAt == at("2027-01-14T14:00:00Z"))
        // In Tokyo it is 10:00 that day.
        let atOnce = after(found, onTheDay, at: "2027-01-14T01:00:00Z", in: "Asia/Tokyo")
        #expect(atOnce?.dueAt == at("2027-01-14T01:00:05Z") && atOnce?.isOffRule == true)
        var rang = onTheDay
        rang.isRead = true
        #expect(after(found, rang, at: "2027-01-14T09:30:00Z", in: "America/New_York") == rang)
        // Also after the event: it is too late only when the event has moved.
        let dayAfter = Reminder(subject: event(14, 10), dueAt: at("2027-01-15T09:00:00Z"), rule: ReminderRule(1, .days, .after))
        #expect(after(.found(dayAfter.subject), dayAfter, at: "2027-01-15T05:00:00Z", in: "Asia/Tokyo")?.dueAt == at("2027-01-15T05:00:05Z"))
        // A moment stays that moment.
        #expect(after(.found(.macEvent()), toCome, in: "America/New_York") == toCome)
    }

    /// It has started when its first day is over: until then, a reminder is still worth something.
    @Test func aWholeDayHasStartedWhenItIsOver() {
        let later = Reminder(subject: wholeDay("2027-01-21"), dueAt: at("2027-01-21T09:00:00Z"), rule: start), today = wholeDay("2027-01-14")
        let atOnce = Reminder(subject: today, dueAt: at("2027-01-14T10:00:05Z"), rule: start, isOffRule: true)
        #expect(after(.found(today), later, at: "2027-01-14T10:00:00Z") == atOnce)
        let inHistory = Reminder(subject: today, dueAt: at("2027-01-15T10:00:00Z"), rule: start, isOffRule: true)
        #expect(after(.found(today), later, at: "2027-01-15T10:00:00Z") == inHistory)
    }

    @Test func aWholeDayThatIsMissingHasUntilMidnight() throws {
        let reminder = Reminder(subject: wholeDay("2027-01-14"), dueAt: at("2027-02-14T09:00:00Z"), rule: monthAfter)
        let stopped = try #require(after(.missing, reminder, at: "2027-01-14T11:00:00Z"))
        #expect(stopped.stoppedAt == at("2027-01-14T11:00:00Z"))
        #expect(after(.missing, stopped, at: "2027-01-14T23:59:00Z") == stopped)
        let over = try #require(after(.missing, stopped, at: "2027-01-15T00:00:00Z"))
        #expect(after(.missing, over, at: "2027-01-15T00:59:00Z") == over && after(.missing, over, at: "2027-01-15T01:00:00Z") == nil)
    }

    /// macOS and the files keep whole seconds.
    @Test func everyTimeIsAWholeSecond() {
        let now = now.addingTimeInterval(0.7)
        #expect(toCome.after(.missing, at: now, in: calendar())?.stoppedAt == self.now)
        #expect(toCome.after(.found(event(10, 18)), at: now, in: calendar())?.dueAt == at("2027-01-10T12:00:05Z"))
        #expect(toCome.after(.found(event(10, 11)), at: now, in: calendar())?.dueAt == self.now)
    }

    // MARK: Saved in the sheet

    @Test func aNewTitleInTheSheetChangesNothingElse() {
        let named = ReminderSubject.macEvent(title: "Dentist, new address")
        #expect(all.map { $0.saved(with: named, openedAt: now, in: calendar()).dueAt } == all.map(\.dueAt))
        #expect(all.map { $0.saved(with: named, openedAt: now, in: calendar()) } == all.map { after(.found(named), $0) })
    }

    /// The sheet has said when each of them comes, or that it is over.
    @Test func theSheetDecidesWhenEachComes() {
        let later = event(20), closer = event(10, 18)
        let again = Reminder(subject: later, dueAt: at("2027-01-13T16:00:00Z"), rule: weekBefore)
        #expect([wentOff, putOff].map { $0.saved(with: later, openedAt: now, in: calendar()) } == [again, again])
        let over = Reminder(subject: closer, dueAt: at("2027-01-09T18:00:00Z"), isRead: true, rule: dayBefore)
        #expect(toCome.saved(with: closer, openedAt: now, in: calendar()) == over)
    }
}

/// It is 10 January 2027, 12:00 in Lisbon. The event is on the 14th, from 16:00 to 16:30.
@MainActor @Suite struct ChangedEventStoreTests {
    private let scheduler = FakeScheduler(), storage = MemoryStorage(), clock = Clock()
    private let event = ReminderSubject.macEvent()

    init() { clock.now = at("2027-01-10T12:00:00Z") }

    private func makeStore() -> ReminderStore {
        ReminderStore(scheduler: scheduler, storage: storage, now: { [clock] in clock.now }, calendar: { [scheduler] in scheduler.calendar })
    }

    /// What waits in macOS is what is to come.
    private func isInSync(_ store: ReminderStore) -> Bool { scheduler.ids == Set(store.upcoming.filter { $0.stoppedAt == nil }.map(\.id)) }

    /// Two for one moment would be one, and a rule would be lost.
    @Test func severalAtOnceAreAllThere() async {
        let store = makeStore(), start = at("2027-01-10T12:05:00Z")
        await store.add([dayBefore, hourBefore, minutesBefore], to: event)
        await store.apply([event.id: .found(.macEvent(.moments(start, to: start.addingTimeInterval(1800))))])
        #expect(store.upcoming.map(\.dueAt) == ["12:00:05", "12:00:06", "12:00:07"].map { at("2027-01-10T\($0)Z") })
        #expect(Set(store.upcoming.map(\.rule)) == [dayBefore, hourBefore, minutesBefore] && isInSync(store))
        #expect(makeStore().upcoming == store.upcoming)
    }

    /// In the history they need seconds of their own too, and none that is still to come.
    @Test func severalThatAreTooLateAreAllThere() async {
        let store = makeStore(), start = at("2027-01-10T11:00:00Z")
        await store.add([dayBefore, hourBefore], to: event)
        await store.apply([event.id: .found(.macEvent(.moments(start, to: start.addingTimeInterval(1800))))])
        #expect(store.history.map(\.dueAt) == [at("2027-01-10T12:00:00Z"), at("2027-01-10T11:59:59Z")] && store.unreadCount == 2)
        #expect(store.upcoming.isEmpty && scheduler.ids.isEmpty)
    }

    /// In January these are two days, and from April to May only one. The second one is a second late then, and otherwise as its rule says.
    @Test func twoForOneMomentKeepTheirWords() async {
        let store = makeStore(), april = ReminderSubject.macEvent(moments("2027-04-14T16:00:00Z", "2027-04-14T16:30:00Z"))
        await store.add([monthAfter, ReminderRule(30, .days, .after)], to: event)
        await store.apply([event.id: .found(april)])
        let both = store.all, words = scheduler.texts.values.map(\.body).sorted()
        #expect(both.map(\.dueAt) == [at("2027-05-14T08:00:00Z"), at("2027-05-14T08:00:01Z")])
        #expect(words == ["You did this 30 days ago, on 14 April", "You did this a month ago, on 14 April"])
        for time in both.map(\.dueAt) {
            clock.now = time
            await store.sync()
            #expect(store.all == both && scheduler.texts.values.map(\.body).sorted() == words)
        }
        #expect(store.unread.count == 2)
    }

    /// The one that went off must not ring again.
    @Test func aNewTitleRingsNothingAgain() async throws {
        let store = makeStore()
        await store.add([dayBefore, minutesBefore], to: event)
        clock.now = at("2027-01-13T16:01:00Z")
        let old = try #require(store.all.first)
        scheduler.goOff([old.id])
        await store.sync()
        let scheduled = scheduler.scheduled
        await store.apply([event.id: .found(.macEvent(title: "Dentist, new address"))])
        #expect(scheduler.scheduled == scheduled + 1 && isInSync(store) && scheduler.shown == [old.id])
        #expect(scheduler.texts.values.map(\.title) == ["Dentist, new address"])
        #expect(store.all.map(\.subject.title) == ["Dentist, new address", "Dentist, new address"] && store.all.map(\.dueAt) == [old.dueAt, at("2027-01-14T15:50:00Z")])
    }

    @Test func anEventWithANewIDTakesItsRemindersAlong() async {
        let store = makeStore(), other = ReminderSubject.macEvent(id: "B")
        await store.add([dayBefore, minutesBefore], to: event)
        await store.apply([event.id: .found(other)])
        #expect(store.all.map(\.subject) == [other, other] && isInSync(store) && scheduler.ids.allSatisfy { $0.hasPrefix("event:B@") })
    }

    /// One that went off, and comes again: its old notification would lead nowhere.
    @Test func whatComesAgainLeavesNotificationCenter() async throws {
        let store = makeStore(), moved = ReminderSubject.macEvent(moments("2027-01-20T16:00:00Z", "2027-01-20T16:30:00Z"))
        await store.add([dayBefore], to: event)
        clock.now = at("2027-01-13T16:01:00Z")
        scheduler.goOff(scheduler.ids)
        await store.sync()
        await store.apply([event.id: .found(moved)])
        #expect(store.upcoming.map(\.dueAt) == [at("2027-01-19T16:00:00Z")] && store.history.isEmpty)
        #expect(scheduler.shown.isEmpty && isInSync(store))
    }

    @Test func aStoppedOneIsTakenBack() async {
        let store = makeStore()
        await store.add([dayBefore, monthAfter], to: event)
        await store.set(.pr(1), .in1Hour)
        await store.apply([event.id: .missing])
        #expect(store.upcoming.count == 3 && store.upcoming.count { $0.stoppedAt == clock.now } == 2 && scheduler.ids.count == 1 && isInSync(store))
        #expect(makeStore().upcoming == store.upcoming)
        await store.apply([event.id: .found(event)])
        #expect(!store.upcoming.contains { $0.stoppedAt != nil } && scheduler.ids.count == 3 && isInSync(store))
    }

    /// The event was cancelled after its reminder came, and then the person wants to be reminded again. Whether that reminder comes can't depend
    /// on when Tug looks next: before the event would have started, or after that.
    @Test(arguments: ["2027-01-14T15:55:00Z", "2027-01-14T16:05:00Z"]) func whatIsPutOffWaitsForItsEventToo(look: String) async throws {
        let store = makeStore()
        await store.add([hourBefore], to: event)
        clock.now = at("2027-01-14T15:10:00Z")
        await store.apply([event.id: .missing])
        clock.now = at("2027-01-14T15:20:00Z")
        await store.apply([event.id: .missing])
        await store.snooze(try #require(store.history.first).id)
        #expect(store.all.map(\.dueAt) == [at("2027-01-14T16:20:00Z")] && store.all.map(\.stoppedAt) == [at("2027-01-14T15:10:00Z")])
        clock.now = at(look)
        await store.apply([event.id: .missing])
        #expect(store.all.count == 1 && store.all.first?.stoppedAt != nil && scheduler.ids.isEmpty)

        // The event is back, and then it is gone again.
        await store.apply([event.id: .found(event)])
        #expect(store.all.map(\.dueAt) == [at("2027-01-14T16:20:00Z")] && store.all.first?.stoppedAt == nil && isInSync(store))
        await store.add([monthAfter], to: event)
        #expect(store.all.last?.stoppedAt == nil && isInSync(store))
    }

    /// So nobody knows about the event.
    @Test func whatIsPutOffWithoutItsCalendarComes() async throws {
        let store = makeStore()
        await store.add([hourBefore], to: event)
        clock.now = at("2027-01-14T15:10:00Z")
        await store.apply([event.id: .unknown])
        await store.snooze(try #require(store.history.first).id)
        #expect(store.all.map(\.dueAt) == [at("2027-01-14T16:10:00Z")] && store.all.first?.stoppedAt == nil && isInSync(store))
    }

    /// The event took place, and its account dropped it later.
    @Test func whatIsPutOffAfterTheEventComes() async throws {
        let store = makeStore()
        await store.add([monthAfter], to: event)
        clock.now = at("2027-02-14T09:10:00Z")
        await store.apply([event.id: .missing])
        await store.snooze(try #require(store.history.first).id)
        #expect(store.all.map(\.dueAt) == [at("2027-02-14T10:10:00Z")] && store.all.first?.stoppedAt == nil && isInSync(store))
        #expect(scheduler.texts.values.map(\.body) == ["You did this on 14 January"])
    }

    /// Tug looks after each change in the Calendar app, and mostly there is nothing to do.
    @Test func withoutAChangeNothingIsWritten() async {
        let store = makeStore()
        await store.add([dayBefore, monthAfter], to: event)
        #expect(storage.files["reminders.json"] != nil)
        let untouched = Data("untouched".utf8), scheduled = scheduler.scheduled, asked = scheduler.asked
        storage.write(untouched, to: "reminders.json")
        await store.apply([event.id: .found(event), "event:other": .missing])
        #expect(storage.files["reminders.json"] == untouched && scheduler.scheduled == scheduled && scheduler.asked == asked)
    }

    /// No window has to be open for that, and an own event counts too.
    @Test func anotherTimeZoneCounts() async {
        let store = makeStore(), own = ReminderSubject.event(days("2027-01-14"))
        await store.add([ReminderRule(0, .minutes, .before)], to: own)
        await store.add([minutesBefore], to: event)
        await store.sync()
        #expect(scheduler.texts.values.map(\.body).sorted() == ["14 January, all day", "Starts in 10 minutes, at 16:00"])
        scheduler.calendar = calendar(in: "America/New_York")
        await store.sync()
        #expect(store.upcoming.map(\.dueAt) == [at("2027-01-14T14:00:00Z"), at("2027-01-14T15:50:00Z")] && isInSync(store))
        #expect(scheduler.texts.values.map(\.body).sorted() == ["14 January, all day", "Starts in 10 minutes, at 11:00"])
        // Also when the Mac came back while Tug was closed.
        scheduler.calendar = calendar()
        await makeStore().sync()
        #expect(scheduler.texts.values.map(\.body).sorted() == ["14 January, all day", "Starts in 10 minutes, at 16:00"])
    }

    @Test func savingWithChanges() async throws {
        let store = makeStore(), own = ReminderSubject.event(), moved = ReminderSubject.event(moments("2027-01-20T16:00:00Z", "2027-01-20T16:30:00Z"))
        await store.add([dayBefore, minutesBefore], to: own)
        await store.add([dayBefore], to: event)
        let gone = try #require(store.all.first { $0.rule == dayBefore && $0.subject == own })
        await store.save(moved, adding: [monthAfter], deleting: [gone.id], openedAt: clock.now)
        #expect(store.all.filter { $0.subject == moved }.map(\.dueAt) == [at("2027-01-20T15:50:00Z"), at("2027-02-20T09:00:00Z")])
        #expect(store.all.count == 3 && isInSync(store) && store.problem == nil)
        await store.save(own, adding: [], deleting: [], openedAt: clock.now)
        #expect(store.upcoming.map(\.dueAt) == [at("2027-01-13T16:00:00Z"), at("2027-01-14T15:50:00Z"), at("2027-02-14T09:00:00Z")] && isInSync(store))
    }

    /// The sheet may not have said so. One that moved is unread, and a new one can't be set anymore.
    @Test func whatPassesWhileTheSheetIsOpenIsNotLost() async {
        let store = makeStore(), openedAt = clock.now, soon = ReminderSubject.event(moments("2027-01-10T13:00:00Z", "2027-01-10T13:30:00Z"))
        await store.add([hourBefore, minutesBefore], to: .event())
        clock.now = at("2027-01-10T12:55:20Z")
        await store.save(soon, adding: [ReminderRule(8, .minutes, .before), start], deleting: [], openedAt: openedAt)
        // An hour before is when the sheet opened.
        #expect(store.history.map(\.rule) == [minutesBefore, hourBefore] && store.unread.map(\.rule) == [minutesBefore])
        #expect(store.upcoming.map(\.rule) == [start] && isInSync(store) && store.problem == .failed("That time has already passed"))
    }

    /// The person may have switched the notifications off since then. What is there already moves all the same.
    @Test func savingWithoutPermissionMovesTheOthers() async {
        let store = makeStore(), moved = ReminderSubject.event(moments("2027-01-20T16:00:00Z", "2027-01-20T16:30:00Z"))
        await store.add([dayBefore], to: .event())
        scheduler.isAllowed = false
        await store.save(moved, adding: [monthAfter], deleting: [], openedAt: clock.now)
        #expect(store.all.map(\.dueAt) == [at("2027-01-19T16:00:00Z")] && store.problem == .notAllowed && isInSync(store))
    }

    /// As after going back to an older version of the data.
    @Test func aStartRingsNothing() async throws {
        let store = makeStore()
        await store.add([dayBefore, minutesBefore], to: event)
        await store.add([minutesBefore], to: .event())
        await store.apply([event.id: .missing])
        clock.now = at("2027-02-01T12:00:00Z")
        scheduler.ids = []
        let scheduled = scheduler.scheduled, next = makeStore()
        await next.sync()
        #expect(scheduler.scheduled == scheduled && scheduler.ids.isEmpty && next.history.map(\.subject) == [.event()])
        #expect(next.upcoming.count == 2 && next.upcoming.allSatisfy { $0.stoppedAt != nil })
    }
}
