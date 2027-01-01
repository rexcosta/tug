import Foundation
import Testing
import TestSupport
@testable import CalendarFeature

@MainActor @Suite(.timeLimit(.minutes(2))) struct CalendarAccessTests {
    private let setup = CalendarSetup()
    private let dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-14"))

    init() { setup.mac.events = [macEvent("Team standup")] }

    @Test(arguments: [CalendarAccess.notAsked, .refused, .restricted])
    func withoutAccessOnlyOwnEventsShow(access: CalendarAccess) async {
        setup.mac.access = access
        let store = await setup.openStore()
        store.save(dentist)
        #expect(store.access == access && store.list == ["2027-01-14 Dentist"] && store.calendars.isEmpty)
        #expect(!store.isWaiting && setup.mac.reads.isEmpty)
    }

    @Test func itAsksOnlyWhenThePersonWants() async {
        setup.mac.access = .notAsked
        let store = await setup.openStore()
        store.cameToFront()
        store.refresh()
        await store.read()
        #expect(setup.mac.requests == 0 && store.access == .notAsked)

        let trigger = store.readTrigger
        await store.requestAccess()
        #expect(setup.mac.requests == 1 && store.access == .full && store.readTrigger != trigger && store.isWaiting)
        await store.read()
        #expect(store.list == ["2027-01-14 Team standup"])
    }

    @Test func aPersonCanSayNo() async {
        (setup.mac.access, setup.mac.answer) = (.notAsked, .refused)
        let store = await setup.openStore()
        await store.requestAccess()
        #expect(store.access == .refused && !store.isWaiting)
    }

    /// In System Settings, while Tug is open.
    @Test func accessComesAndGoes() async throws {
        setup.mac.access = .refused
        let store = await setup.openStore()
        store.save(dentist)

        setup.mac.access = .full
        store.cameToFront()
        await store.read()
        #expect(store.list == ["2027-01-14 Dentist", "2027-01-14 Team standup"] && store.calendars == [.work, .home])
        store.selection = .event(try #require(store.days.first?.rows.last).event.id, on: day("2027-01-14"))
        #expect(store.selected?.title == "Team standup")

        setup.mac.access = .refused
        store.cameToFront()
        #expect(store.access == .refused && store.list == ["2027-01-14 Dentist"] && store.selected == nil && store.calendars.isEmpty)
        #expect(!store.isWaiting)
    }

    /// Also when the list is months away from it, and Tug only remembers it.
    @Test func withoutAccessNoEventOfCalendarIsSelected() async throws {
        let store = await setup.openStore()
        store.selection = .event(try #require(store.days.first?.rows.first).event.id, on: day("2027-01-14"))
        store.move(months: 6)
        await store.read()
        #expect(store.selected?.title == "Team standup")
        setup.mac.access = .refused
        store.cameToFront()
        #expect(store.selected == nil)
    }

    /// The access went away during the first reading, and is back. Else the window would say that it reads, until something changes.
    @Test func whatIsInterruptedIsReadAgain() async {
        let mac = setup.mac
        mac.beforeAnswer = { mac.isInterrupted = mac.reads.count == 1 }
        let store = await setup.openStore()
        #expect(!store.isWaiting && store.list == ["2027-01-14 Team standup"] && mac.reads.count == 2)
    }

    /// macOS gives an empty list then, and no error. It must not look like a free day.
    @Test func accessThatGoesDuringAReadingIsNoAnswer() async {
        let store = await setup.openStore(), mac = setup.mac
        mac.isInterrupted = true
        store.cameToFront()
        await store.read()
        #expect(store.access == .full && store.list == ["2027-01-14 Team standup"] && mac.reads.count == 3)

        mac.isInterrupted = false
        mac.beforeAnswer = { mac.access = .refused }
        await store.read()
        #expect(store.access == .refused && store.list == ["2027-01-14"] && !store.isWaiting && mac.refusals == 0)
    }
}
