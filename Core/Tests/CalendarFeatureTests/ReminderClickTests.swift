import AppKit
import Shared
import Testing
import TestSupport
@testable import CalendarFeature

/// What a click on a reminder of an event does, in the panel or on its notification. It is 14 January 2027, 14:20 in Lisbon.
@MainActor @Suite(.timeLimit(.minutes(2))) struct ReminderClickTests {
    private let setup = CalendarSetup()
    private let dentist = macEvent("Dentist", moments("2027-02-20T10:00:00Z", "2027-02-20T10:45:00Z"), place: "Main Street 12")

    private func subject(_ event: MacEvent) -> ReminderSubject { ReminderSubject(event, among: [event], in: calendar()) }
    private func page(_ store: CalendarStore) -> [String] { spoken(in: draw(EventPage(others: OtherFeatures()).environment(store))) }

    @Test func itGoesToOneThatIsOnlyInTug() {
        let store = setup.makeStore(), own = OwnEvent(id: UUID(), title: "Renew the domain", notes: "", time: days("2027-01-25", "2027-01-26"))
        store.save(own)
        store.leave()
        // Two days later. The reminder has the title and the time of before, as in an old notification.
        setup.now = at("2027-01-16T08:00:00Z")
        store.show(ReminderSubject(event: .init(own: own.id, time: days("2027-01-20")), title: "Domain"))
        #expect(store.chosenDay == day("2027-01-25") && store.selection == .event(.own(own.id), on: day("2027-01-25")))
        #expect(store.selected?.title == "Renew the domain" && store.today == day("2027-01-16"))
    }

    @Test func itGoesToOneOfCalendar() async {
        setup.mac.events = [dentist]
        let store = await setup.openStore()
        store.show(subject(dentist))
        #expect(store.chosenDay == day("2027-02-20") && store.selection == .event(dentist.eventID, on: day("2027-02-20")))
        #expect(store.selected?.title == "Dentist" && page(store).contains("Main Street 12"))
    }

    /// The click can start Tug.
    @Test func itWaitsForTheFirstReading() async {
        let moved = macEvent("Dentist", days("2027-03-02")), store = setup.makeStore()
        setup.mac.events = [moved]
        store.show(subject(dentist))
        #expect(store.chosenDay == day("2027-02-20") && store.selected == nil && store.sought == subject(dentist))
        let meanwhile = page(store)
        #expect(meanwhile.contains("Dentist") && meanwhile.contains("Saturday 20 February, 10:00 – 10:45") && meanwhile.contains("Work"))
        #expect(!meanwhile.contains("Not in Calendar anymore") && !meanwhile.contains("Tug can’t find this event."))
        await store.read()
        #expect(store.chosenDay == day("2027-03-02") && store.selected?.time == days("2027-03-02") && store.sought == nil)
    }

    /// Tug follows the events with reminders, and they can move further than the window reads.
    @Test func itKnowsWhereAFollowedOneIs() async {
        let moved = macEvent("Dentist", days("2028-05-02")), reminders = FakeReminders(), store = setup.makeStore()
        setup.mac.events = [moved]
        reminders.all = [Reminder(subject: subject(dentist), dueAt: at("2027-02-19T10:00:00Z"))]
        let following = Task { await store.follow(reminders, center: NotificationCenter()) { _ = try? await Task.sleep(for: $0) } }
        await until { store.followed.count == 1 }
        store.show(subject(moved))
        #expect(store.chosenDay == day("2028-05-02") && store.selected?.title == "Dentist" && store.isWaiting)
        await store.read()
        #expect(store.selected?.time == days("2028-05-02") && store.list == ["2028-05-02 Dentist"])
        following.cancel()
        await following.value
    }

    /// The click can also come before the first look.
    @Test func theFirstLookFindsItToo() async {
        let moved = macEvent("Dentist", days("2028-05-02")), reminders = FakeReminders(), store = setup.makeStore()
        setup.mac.events = [moved]
        reminders.all = [Reminder(subject: subject(dentist), dueAt: at("2027-02-19T10:00:00Z"))]
        store.show(subject(dentist))
        let following = Task { await store.follow(reminders, center: NotificationCenter()) { _ = try? await Task.sleep(for: $0) } }
        await until { store.selected != nil }
        #expect(store.chosenDay == day("2028-05-02") && store.selected?.time == days("2028-05-02"))
        following.cancel()
        await following.value
    }

    @Test func thePersonCanHaveGoneOn() async {
        let moved = macEvent("Dentist", days("2027-03-02")), store = setup.makeStore()
        setup.mac.events = [moved]
        store.show(subject(dentist))
        store.choose(day("2027-02-01"))
        await store.read()
        #expect(store.chosenDay == day("2027-02-01") && store.selected?.title == "Dentist")
    }

    /// Hiding is only for the list and the month.
    @Test func aHiddenOneShowsOnTheRight() async {
        setup.mac.events = [dentist]
        let store = await setup.openStore()
        store.hide(true, .work)
        store.show(subject(dentist))
        #expect(store.selected?.title == "Dentist" && store.list == ["2027-02-20"])
    }

    @Test func aGoneOneShowsWhatTheReminderHas() async {
        let store = await setup.openStore()
        store.show(subject(dentist))
        await store.read()
        #expect(store.chosenDay == day("2027-02-20") && store.selected == nil)
        #expect(Set(page(store)).isSuperset(of: ["Dentist", "Saturday 20 February, 10:00 – 10:45", "Work", "Not in Calendar anymore"]))

        // Its calendar is gone, or Tug may not look: then nobody knows.
        setup.mac.calendars = [.home]
        await store.read()
        #expect(page(store).contains("Tug can’t find this event.") && !page(store).contains("Not in Calendar anymore"))
        (setup.mac.calendars, setup.mac.access) = ([.work, .home], .refused)
        store.cameToFront()
        #expect(page(store).contains("Tug can’t find this event."))

        let own = ReminderSubject(event: .init(own: UUID(), time: days("2027-01-20")), title: "Renew the domain")
        store.show(own)
        #expect(Set(page(store)).isSuperset(of: ["Renew the domain", "Wednesday 20 January, all day", "Only in Tug", "Tug can’t find this event."]))
        #expect(!press("Edit…", in: draw(EventPage(others: OtherFeatures()).environment(store))))
    }

    /// It was three days ago, and the person has deleted it since then.
    @Test func itDoesNotGoToTheNextOneOfThatWeek() async {
        setup.mac.events = [macEvent("Gym", moments("2027-01-15T18:00:00Z", "2027-01-15T19:00:00Z"), id: "B")]
        let store = await setup.openStore(), monday = macEvent("Gym", moments("2027-01-11T18:00:00Z", "2027-01-11T19:00:00Z"), id: "A")
        store.show(subject(monday))
        await store.read()
        #expect(store.chosenDay == day("2027-01-11") && store.selected == nil)
        #expect(Set(page(store)).isSuperset(of: ["Gym", "Monday 11 January, 18:00 – 19:00", "Not in Calendar anymore"]))
    }

    /// Until then, nobody knows. One that is only in Tug needs no look.
    @Test func itSaysNothingBeforeItHasLooked() async throws {
        let store = await setup.openStore(), conference = macEvent("Conference", days("2031-07-01"))
        #expect(store.searchResult(for: try #require(CalendarEvent(subject(conference), in: calendar()))) == nil)
        let own = ReminderSubject(event: .init(own: UUID(), time: days("2031-07-01")), title: "Renew the domain")
        #expect(store.searchResult(for: try #require(CalendarEvent(own, in: calendar()))) == "Tug can’t find this event.")
    }

    /// Nothing of the Calendar app shows any more then.
    @Test func withoutAccessItIsGone() async {
        setup.mac.events = [dentist]
        let store = await setup.openStore()
        store.show(subject(dentist))
        store.move(months: 8)
        await store.read()
        #expect(store.selected?.title == "Dentist")
        setup.mac.access = .refused
        store.cameToFront()
        #expect(store.selected == nil)
    }
}
