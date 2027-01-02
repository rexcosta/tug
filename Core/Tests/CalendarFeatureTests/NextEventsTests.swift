import Foundation
import Shared
import Testing
import TestSupport
@testable import CalendarFeature

/// What the calendar tells the dashboard. It is Thursday, 14 January 2027, 14:20 in Lisbon, and the Calendar window is closed.
@MainActor @Suite(.timeLimit(.minutes(2))) struct NextEventsTests {
    private let setup = CalendarSetup()
    private let dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z"))

    /// The dashboard has asked once.
    private func lookedStore() async -> CalendarStore {
        let store = setup.makeStore()
        await store.lookAhead()
        return store
    }

    private func titles(_ store: CalendarStore) -> [String] { store.next.map(\.title) }

    // MARK: Which ones

    /// The same 60 days as in the list of the window. In each day, what is all day comes first, as there.
    @Test func theyGoFromNowOn() async {
        setup.mac.events = [
            macEvent("Day 61", days("2027-03-15")), macEvent("Day 60", days("2027-03-14")), macEvent("Yesterday", days("2027-01-13")),
            macEvent("Tomorrow", moments("2027-01-15T09:00:00Z", "2027-01-15T10:00:00Z")), macEvent("All day", days("2027-01-14")),
            macEvent("Going on", moments("2027-01-14T14:00:00Z", "2027-01-14T14:21:00Z")),
            macEvent("Over", moments("2027-01-14T14:00:00Z", "2027-01-14T14:20:00Z")),
        ]
        let store = setup.makeStore()
        store.save(dentist)
        await store.lookAhead()
        #expect(titles(store) == ["All day", "Going on", "Dentist", "Tomorrow", "Day 60"])
    }

    /// The list of the window has it on each of its days. The days of a series are events of their own.
    @Test func oneOverSeveralDaysIsThereOnce() async {
        let friday = moments("2027-01-15T09:30:00Z", "2027-01-15T09:45:00Z"), monday = moments("2027-01-18T09:30:00Z", "2027-01-18T09:45:00Z")
        setup.mac.events = [
            macEvent("Holiday", days("2027-01-11", "2027-01-20")), macEvent("Night train", moments("2027-01-14T22:00:00Z", "2027-01-15T06:00:00Z")),
            macEvent("Standup", friday, repeats: true), macEvent("Standup", monday, repeats: true),
        ]
        #expect(titles(await lookedStore()) == ["Holiday", "Night train", "Standup", "Standup"])
    }

    /// The dashboard asks every minute. For those that are only in Tug, that needs no access.
    @Test(arguments: [CalendarAccess.full, .refused]) func whatIsOverLeaves(access: CalendarAccess) async {
        setup.mac.access = access
        let store = setup.makeStore()
        store.save(dentist)
        store.save(OwnEvent(id: UUID(), title: "Call", notes: "", time: moments("2027-01-14T14:00:00Z", "2027-01-14T14:30:00Z")))
        await store.lookAhead()
        #expect(titles(store) == ["Call", "Dentist"])
        setup.now = at("2027-01-14T14:30:00Z")
        await store.lookAhead()
        #expect(titles(store) == ["Dentist"])
    }

    /// macOS can say too late that a new day began, such as when the Mac wakes up.
    @Test func aNewDayBegins() async {
        setup.mac.events = [macEvent("Party", days("2027-01-14")), macEvent("Review", days("2027-01-15")), macEvent("Day 61", days("2027-03-15"))]
        let store = await lookedStore()
        #expect(titles(store) == ["Party", "Review"])
        setup.now = at("2027-01-15T07:00:00Z")
        await store.lookAhead()
        #expect(store.today == day("2027-01-15") && titles(store) == ["Review", "Day 61"])
    }

    @Test func whatIsHiddenInTheWindowDoesNotShow() async {
        setup.mac.events = [macEvent("Standup", days("2027-01-15")), macEvent("Swimming", days("2027-01-16"), in: .home)]
        let store = await setup.openStore()
        store.save(dentist)
        await store.lookAhead()
        #expect(titles(store) == ["Dentist", "Standup", "Swimming"])
        store.hide(true, .work)
        #expect(titles(store) == ["Dentist", "Swimming"])
        store.hidesOwn = true
        #expect(titles(store) == ["Swimming"])
    }

    /// The Mac gives the calendar another ID, and later the person gives it another name. Each of these looks is after a start of Tug.
    @Test func aHiddenCalendarStaysHiddenWhileTheWindowIsClosed() async {
        let store = await setup.openStore()
        store.hide(true, .work)
        for name in ["Work", "Job"] {
            let work = MacCalendarInfo(id: "work-2", name: name, account: "Example Mail", color: .blue)
            setup.mac.calendars = [work, .home]
            setup.mac.events = [macEvent("Standup", days("2027-01-15"), in: work), macEvent("Swimming", days("2027-01-16"), in: .home)]
            #expect(titles(await lookedStore()) == ["Swimming"])
        }
    }

    // MARK: When it reads

    /// As when Tug runs, without the hour after which it looks for the events of the reminders again.
    private func withTug(_ test: (CalendarStore, FakeReminders) async -> Void) async {
        let store = setup.makeStore(), reminders = FakeReminders(), hours = AsyncStream.makeStream(of: Void.self)
        let following = Task {
            await store.follow(reminders, center: NotificationCenter()) { time in
                if time >= .seconds(3600) { for await _ in hours.stream { return } }
            }
        }
        await until { setup.mac.isFollowed && reminders.looks == 1 }
        await test(store, reminders)
        following.cancel()
        await following.value
    }

    /// Without the dashboard, Tug reads only for the window and the reminders.
    @Test func onceAskedItFollowsTheCalendarApp() async {
        await withTug { store, reminders in
            setup.mac.events = [macEvent("Review", days("2027-01-20"))]
            setup.mac.change()
            await until { reminders.looks == 2 }
            #expect(setup.mac.reads.isEmpty && !store.knowsNext)

            await store.lookAhead()
            #expect(titles(store) == ["Review"] && store.knowsNext && setup.mac.reads.count == 1)
            setup.mac.events = [macEvent("Review", days("2027-01-20")), macEvent("Call", days("2027-01-19"))]
            setup.mac.change()
            await until { store.next.count == 2 }
            #expect(titles(store) == ["Call", "Review"])
        }
    }

    /// An account that syncs changes one event after the other, and after each change, Tug reads again. It doesn't wait for the last one.
    @Test(arguments: [(["Old", "New"], [["Old"], ["New"]]), (["New", "Old"], [["New"], ["New"]])])
    func theNewestAnswerCounts(order: [String], shown: [[String]]) async throws {
        let store = setup.makeStore()
        var looks: [String: (gate: Gate, task: Task<Void, Never>)] = [:]
        for title in ["Old", "New"] {
            let gate = Gate()
            setup.mac.events = [macEvent(title, days("2027-01-20"))]
            setup.mac.beforeAnswer = { await gate.pass() }
            looks[title] = (gate, Task { await store.lookAhead() })
            await gate.waitForArrival()
        }
        for (title, now) in zip(order, shown) {
            let look = try #require(looks[title])
            await look.gate.open()
            await look.task.value
            #expect(titles(store) == now)
        }
    }

    /// The person can be in another month there.
    @Test func theWindowHasDaysOfItsOwn() async {
        setup.mac.events = [macEvent("Review", days("2027-01-20")), macEvent("Summer party", days("2027-08-20"))]
        let store = setup.makeStore()
        store.choose(day("2027-08-20"))
        await store.read()
        #expect(store.next.isEmpty && !store.knowsNext)
        let trigger = store.readTrigger
        await store.lookAhead()
        #expect(titles(store) == ["Review"] && store.list == ["2027-08-20 Summer party"])
        #expect(store.chosenDay == day("2027-08-20") && store.readTrigger == trigger && !store.isWaiting)
    }

    @Test func accessComesAndGoes() async {
        (setup.mac.access, setup.mac.events) = (.notAsked, [macEvent("Review", days("2027-01-20"))])
        let store = setup.makeStore()
        store.save(dentist)
        await store.lookAhead()
        #expect(titles(store) == ["Dentist"] && store.knowsNext && setup.mac.requests == 0 && setup.mac.refusals == 0)
        await store.requestAccess()
        await until { store.next.count == 2 }
        #expect(titles(store) == ["Dentist", "Review"])
        setup.mac.access = .refused
        store.cameToFront()
        #expect(titles(store) == ["Dentist"] && store.knowsNext)
    }

    // MARK: To the window

    /// It was open once, in another month, and is closed now. Then it has at once what the dashboard has read.
    @Test func showingOneGoesToItsDay() async throws {
        setup.mac.events = [macEvent("Holiday", days("2027-01-11", "2027-01-16")), macEvent("Review", days("2027-01-20"))]
        let store = setup.makeStore()
        store.choose(day("2026-05-01"))
        await store.read()
        store.save(OwnEvent(id: dentist.id, title: "Dentist", notes: "", time: days("2027-02-10")))
        store.leave()
        await store.lookAhead()
        let next = store.next
        try #require(next.map(\.title) == ["Holiday", "Review", "Dentist"])

        for (event, chosen) in zip(next[1...], ["2027-01-20", "2027-02-10"]) {
            store.show(next: event)
            #expect(store.chosenDay == day(chosen) && store.selected == event && !store.isWaiting)
            #expect(store.selection == .event(event.id, on: day(chosen)))
        }
        // It goes on, and the list of today has it too.
        store.show(next: next[0])
        #expect(store.chosenDay == store.today && store.selected == next[0] && store.selection == .event(next[0].id, on: store.today))
        // The window reads again, also for the same one.
        let trigger = store.readTrigger
        store.show(next: next[0])
        #expect(store.readTrigger != trigger)
        // The Mac wakes up, and nobody has told Tug that a new day began.
        setup.now = at("2027-01-15T07:00:00Z")
        store.show(next: next[0])
        #expect(store.chosenDay == day("2027-01-15"))
    }

    /// Nothing was read then, and the window keeps what it has.
    @Test func withoutAccessThoseOfTugShowToo() async throws {
        setup.mac.access = .refused
        let store = setup.makeStore()
        store.save(dentist)
        store.leave()
        await store.lookAhead()
        store.show(next: try #require(store.next.first))
        #expect(store.chosenDay == store.today && store.selected?.title == "Dentist")
    }

    /// When one of two goes, its reminder must not move to the other one. So the reminder has to know of the other one, also when that is over.
    @Test func itsReminderKnowsOfAnotherOneInItsWeek() async throws {
        let monday = macEvent("Gym", moments("2027-01-11T18:00:00Z", "2027-01-11T19:00:00Z"), id: "A")
        let friday = macEvent("Gym", moments("2027-01-15T18:00:00Z", "2027-01-15T19:00:00Z"), id: "B")
        setup.mac.events = [monday, friday]
        let store = await lookedStore(), event = try #require(store.next.first), subject = store.subject(ofNext: event)
        #expect(subject == ReminderSubject(friday, among: [monday, friday], in: calendar()) && subject.event?.mac?.isOnlyOfWeek == false)
    }
}
