import AppKit
import Shared
import Testing
import TestSupport
@testable import CalendarFeature

/// It is 14 January 2027, 14:20 in Lisbon, and the window is closed.
@MainActor @Suite(.timeLimit(.minutes(2))) struct EventFollowerTests {
    private let setup = CalendarSetup(), reminders = FakeReminders(), center = NotificationCenter()
    /// Each one moves the clock by an hour.
    private let hours = AsyncStream.makeStream(of: Void.self)
    private let dentist = macEvent("Dentist", moments("2027-01-20T10:00:00Z", "2027-01-20T10:45:00Z"))
    private let moved = macEvent("Dentist", moments("2027-02-03T10:00:00Z", "2027-02-03T10:45:00Z"))

    private func subject(_ event: MacEvent) -> ReminderSubject { ReminderSubject(event, among: [event], in: calendar()) }
    private func reminder(of subject: ReminderSubject) -> Reminder { Reminder(subject: subject, dueAt: at("2027-01-19T10:00:00Z"), rule: ReminderRule(1, .days, .before)) }

    /// Tug has started, and quits when the test is over.
    private func withTug(_ test: (CalendarStore) async -> Void) async {
        let store = setup.makeStore()
        let following = Task {
            await store.follow(reminders, center: center) { time in
                if time >= .seconds(3600) { for await _ in hours.stream { return } }
            }
        }
        await test(store)
        following.cancel()
        await following.value
        #expect(!setup.mac.isFollowed)
    }

    /// Also when its calendar is hidden there.
    @Test func itFollowsWhileNoWindowIsOpen() async {
        setup.mac.events = [dentist]
        reminders.all = [reminder(of: subject(dentist))]
        await withTug { store in
            store.hide(true, .work)
            await until { reminders.fates.count == 1 }
            #expect(reminders.fates == [["event:Dentist": .found(subject(dentist))]] && store.followed == ["event:Dentist": dentist])
            setup.mac.events = [moved]
            setup.mac.change()
            await until { reminders.fates.count == 2 }
            #expect(reminders.fates.last == ["event:Dentist": .found(subject(moved))] && store.followed == ["event:Dentist": moved])
            #expect(store.isHidden(.work) && store.isWaiting)
        }
    }

    /// The window then knows it by both.
    @Test func aNewIDCounts() async {
        let old = macEvent("Lunch", moments("2027-01-20T12:00:00Z", "2027-01-20T13:00:00Z"), id: "A", repeats: true)
        let new = macEvent("Lunch", moments("2027-01-21T12:00:00Z", "2027-01-21T13:00:00Z"), id: "B", planned: "2027-01-20T12:00:00Z", repeats: true)
        setup.mac.events = [new]
        reminders.all = [reminder(of: subject(old))]
        await withTug { store in
            await until { reminders.fates.count == 1 }
            #expect(reminders.fates == [["event:A 2027-01-20T12:00:00Z": .found(subject(new))]])
            #expect(store.followed == ["event:A 2027-01-20T12:00:00Z": new, "event:B 2027-01-20T12:00:00Z": new])
        }
    }

    @Test func aMissingOneIsNotThere() async {
        reminders.all = [reminder(of: subject(dentist))]
        await withTug { store in
            await until { reminders.fates.count == 1 }
            #expect(reminders.fates == [["event:Dentist": .missing]] && store.followed.isEmpty)
        }
    }

    /// It was three days ago.
    @Test func afterItsStartTheNextOneIsAnother() async {
        let monday = macEvent("Gym", moments("2027-01-11T18:00:00Z", "2027-01-11T19:00:00Z"), id: "A")
        setup.mac.events = [macEvent("Gym", moments("2027-01-15T18:00:00Z", "2027-01-15T19:00:00Z"), id: "B")]
        reminders.all = [reminder(of: subject(monday))]
        await withTug { store in
            await until { reminders.fates.count == 1 }
            #expect(reminders.fates == [["event:A": .missing]] && store.followed.isEmpty)
        }
    }

    /// Nothing of the Calendar app is needed for one that is only in Tug.
    @Test func withoutRemindersItReadsNothing() async {
        setup.mac.events = [dentist]
        await withTug { store in
            await until { reminders.looks == 1 }
            let own = ReminderSubject(event: .init(own: UUID(), time: days("2027-01-20")), title: "Renew the domain")
            reminders.all = [reminder(of: own), reminder(of: ReminderSubject(note: UUID(), title: "Release checklist"))]
            store.lookAgain()
            await until { reminders.looks == 2 }
            reminders.all = [reminder(of: subject(dentist))]
            store.lookAgain()
            await until { reminders.fates.count == 1 }
            let reads = setup.mac.reads
            store.lookAgain()
            await until { reminders.fates.count == 2 }
            // Each of the last two read the same, so the first two read nothing.
            #expect(!reads.isEmpty && setup.mac.reads == reads + reads)
        }
    }

    /// The window can know less than half of its week.
    @Test func aNewReminderIsLookedUpAtOnce() async {
        let friday = macEvent("Lunch", days("2027-04-30"), id: "A", repeats: true), saturday = macEvent("Lunch", days("2027-05-01"), id: "A", repeats: true)
        setup.mac.events = [friday, saturday]
        await withTug { store in
            await store.read()
            await until { reminders.looks == 1 }
            reminders.all = [reminder(of: subject(friday))]
            #expect(subject(friday).event?.mac?.isOnlyOfWeek == true)
            store.lookAgain()
            await until { reminders.fates.count == 1 }
            #expect(reminders.all.first?.subject == ReminderSubject(friday, among: [friday, saturday], in: calendar()))
            #expect(reminders.all.first?.subject.event?.mac?.isOnlyOfWeek == false && reminders.all.first?.subject.event?.mac?.isOnlyOfDay == true)
        }
    }

    /// macOS gives four years at most, and leaves out the rest without a word.
    @Test func itReadsFarEnough() async {
        let late = macEvent("Conference", days("2031-07-01", "2031-07-03"))
        setup.mac.events = [dentist, late]
        reminders.all = [reminder(of: subject(late)), reminder(of: subject(dentist))]
        await withTug { store in
            await until { reminders.fates.count == 1 }
            let reads = setup.mac.reads, calendar = calendar()
            // In July, Lisbon has summer time.
            #expect(reads.first?.lowerBound == at("2025-01-20T00:00:00Z") && reads.last?.upperBound == at("2033-07-03T23:00:00Z"))
            #expect(zip(reads, reads.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
            #expect(reads.allSatisfy { $0.upperBound <= calendar.date(byAdding: .year, value: 4, to: $0.lowerBound)! })
            #expect(store.followed == ["event:Dentist": dentist, "event:Conference": late])
        }
    }

    /// It is in more than one of these readings. With a new ID, only one may fit.
    @Test func aVeryLongOneIsStillOne() async {
        let years = days("2026-02-01", "2031-01-31"), new = macEvent("Parental leave", years, id: "B")
        setup.mac.events = [new]
        reminders.all = [reminder(of: subject(macEvent("Parental leave", years, id: "A")))]
        await withTug { _ in
            await until { reminders.fates.count == 1 }
            #expect(setup.mac.reads.count > 1 && reminders.fates == [["event:A": .found(subject(new))]])
        }
    }

    @Test func itLooksAgain() async {
        setup.mac.events = [dentist]
        reminders.all = [reminder(of: subject(dentist))]
        await withTug { store in
            await until { reminders.fates.count == 1 }
            let reasons: [(String, () -> Void)] = [
                ("something changed", { setup.mac.change() }), ("an hour", { hours.continuation.yield() }), ("another hour", { hours.continuation.yield() }),
                ("Tug came to the front", { center.post(name: NSApplication.didBecomeActiveNotification, object: nil) }),
                ("another time zone", { center.post(name: .NSSystemTimeZoneDidChange, object: nil) }),
                ("Refresh", { store.refresh() }), ("the person allowed it", { Task { await store.requestAccess() } }),
            ]
            for (reason, happens) in reasons {
                let count = reminders.fates.count
                happens()
                await until { reminders.fates.count > count }
                #expect(reminders.fates.count > count, "\(reason)")
            }
        }
    }

    /// An account that syncs changes many events in a row, also while Tug looks.
    @Test func manyWishesDuringALookAreOneMore() async {
        let gate = Gate()
        setup.mac.events = [dentist]
        setup.mac.beforeAnswer = { await gate.pass() }
        reminders.all = [reminder(of: subject(dentist))]
        await withTug { store in
            await gate.waitForArrival()
            for _ in 1...20 { store.lookAgain() }
            await gate.open()
            await until { reminders.fates.count == 2 }
            setup.mac.events = [moved]
            store.lookAgain()
            await until { store.followed == ["event:Dentist": moved] }
            #expect(store.followed == ["event:Dentist": moved] && reminders.fates.count == 3)
        }
    }

    /// Tug never asks for it here.
    @Test func withoutAccessNothingChanges() async {
        setup.mac.events = [dentist]
        setup.mac.access = .notAsked
        reminders.all = [reminder(of: subject(dentist))]
        await withTug { store in
            await until { setup.mac.refusals == 1 }
            setup.mac.access = .full
            store.cameToFront()
            await until { store.followed.count == 1 }
            #expect(store.followed == ["event:Dentist": dentist] && reminders.fates.count == 1 && setup.mac.requests == 0)

            // It went away while Tug read, and is back.
            setup.mac.isInterrupted = true
            for _ in 1...2 {
                let looks = reminders.looks
                store.lookAgain()
                await until { reminders.looks > looks }
            }
            #expect(store.followed.count == 1 && reminders.fates.count == 1)

            setup.mac.access = .refused
            store.lookAgain()
            await until { store.followed.isEmpty }
            #expect(store.followed.isEmpty && reminders.fates.count == 1)
        }
    }

    /// The Mac says when midnight passes, but not on the main thread.
    @Test func itFollowsTheDay() async {
        await withTug { store in
            await until { setup.mac.isFollowed }
            setup.now = at("2027-01-15T00:00:00Z")
            await Task.detached { [center] in center.post(name: .NSCalendarDayChanged, object: nil) }.value
            await until { store.today == day("2027-01-15") }
            #expect(store.today == day("2027-01-15") && store.chosenDay == day("2027-01-15"))
            setup.calendar = calendar(in: "Asia/Tokyo")
            center.post(name: .NSSystemTimeZoneDidChange, object: nil)
            await until { store.calendar.timeZone.identifier == "Asia/Tokyo" }
            #expect(store.calendar.timeZone.identifier == "Asia/Tokyo")
            // Such as the first day of the week.
            setup.calendar = calendar(firstWeekday: 1)
            center.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
            await until { store.calendar.firstWeekday == 1 }
            #expect(store.calendar.firstWeekday == 1)
        }
    }
}
