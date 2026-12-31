import Foundation
import SwiftUI
import Testing
import TestSupport
@testable import CalendarFeature

@MainActor @Suite struct HiddenCalendarTests {
    private let setup = CalendarSetup()

    init() {
        setup.mac.events = [macEvent("Team standup"), macEvent("Swimming", days("2027-01-14"), in: .home)]
    }

    @Test func aHiddenCalendarStaysHidden() async {
        let store = await setup.openStore()
        #expect(store.list == ["2027-01-14 Swimming", "2027-01-14 Team standup"] && !store.isHidden(.work))
        store.hide(true, .work)
        #expect(store.list == ["2027-01-14 Swimming"] && store.isHidden(.work) && !store.isHidden(.home))
        #expect(await setup.openStore().list == ["2027-01-14 Swimming"])
        store.hide(false, .work)
        #expect(await setup.openStore().list == ["2027-01-14 Swimming", "2027-01-14 Team standup"])
    }

    @Test func whatIsHiddenIsInTheFile() async {
        let store = await setup.openStore()
        store.hide(true, .work)
        store.hidesOwn = true
        #expect(setup.storage.files["calendar.json"].map { String(decoding: $0, as: UTF8.self) } == """
            {
              "hidden" : [
                {
                  "account" : "Example Mail",
                  "id" : "work-1",
                  "name" : "Work"
                }
              ],
              "hidesOwn" : true,
              "showsReminders" : true
            }
            """)
    }

    /// The Mac gives a calendar another ID after a full sync.
    @Test func itStaysHiddenWithAnotherID() async {
        await setup.openStore().hide(true, .work)
        let again = MacCalendarInfo(id: "work-2", name: "Work", account: "Example Mail", color: .blue)
        let elsewhere = MacCalendarInfo(id: "work-3", name: "Work", account: "iCloud", color: .orange)
        let new = MacCalendarInfo(id: "new-1", name: "Travel", account: "Example Mail", color: .pink)
        setup.mac.calendars = [again, elsewhere, new]
        setup.mac.events = [macEvent("Hidden", in: again), macEvent("Other account", in: elsewhere), macEvent("Trip", in: new)]
        let store = await setup.openStore()
        #expect(store.list == ["2027-01-14 Other account", "2027-01-14 Trip"])
        store.hide(false, again)
        #expect(store.list.contains("2027-01-14 Hidden") && !store.isHidden(again))
    }

    /// The name counts only when the hidden one isn't there any more.
    @Test func twoWithOneNameAreApart() async {
        let other = MacCalendarInfo(id: "work-2", name: "Work", account: "Example Mail", color: .orange)
        setup.mac.calendars = [.work, other]
        setup.mac.events = [macEvent("Hidden"), macEvent("Shown", in: other)]
        let store = await setup.openStore()
        store.hide(true, .work)
        #expect(store.isHidden(.work) && !store.isHidden(other) && store.list == ["2027-01-14 Shown"])
    }

    @Test func hiddenOwnEventsComeBack() async {
        let store = await setup.openStore(), dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-14"))
        store.save(dentist)
        store.hidesOwn = true
        #expect(store.list == ["2027-01-14 Swimming", "2027-01-14 Team standup"] && setup.makeStore().hidesOwn)
        store.save(dentist)
        #expect(!store.hidesOwn && store.list.contains("2027-01-14 Dentist") && !setup.makeStore().hidesOwn)
    }

    /// Hiding it changes only the list and the month.
    @Test func aHiddenEventCanStaySelected() async throws {
        let store = await setup.openStore()
        store.selection = .event(try #require(store.days.first?.rows.last).event.id, on: day("2027-01-14"))
        store.hide(true, .work)
        #expect(store.selected?.title == "Team standup")
    }

    @Test func aDamagedFileIsSetAside() async {
        setup.storage.write(Data("{".utf8), to: "calendar.json")
        #expect(await setup.openStore().list.count == 2 && setup.storage.setAside == ["calendar.json"])
    }

    @Test func calendarsComeByAccount() async {
        let zoo = MacCalendarInfo(id: "zoo-1", name: "Zoo", account: "Example Mail", color: .pink)
        setup.mac.calendars = [zoo, .holidays, .home, .work]
        #expect(await setup.openStore().calendars == [.work, zoo, .home, .holidays])
    }

    /// One for each calendar, always in the same order, also when it has several events that day. The month also shows days of the ones next to it.
    @Test func theMonthHasMarks() async {
        setup.mac.events = [
            macEvent("Team standup"), macEvent("Design review"), macEvent("Swimming", days("2027-01-14", "2027-01-15"), in: .home),
            macEvent("New Year’s Eve", days("2026-12-31"), in: .home), macEvent("February", days("2027-02-01")),
        ]
        let store = await setup.openStore()
        store.save(OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-15")))
        let marks = store.marks(with: [])
        #expect(marks[day("2027-01-14")] == DayMarks(calendars: [.work, .home], hasOwn: false, count: 3))
        #expect(marks[day("2027-01-15")] == DayMarks(calendars: [.home], hasOwn: true, count: 2))
        #expect(marks[day("2026-12-31")]?.count == 1 && marks[day("2027-02-01")] == nil && marks[day("2027-01-16")] == nil)
        store.hide(true, .home)
        #expect(store.marks(with: [])[day("2027-01-14")] == DayMarks(calendars: [.work], hasOwn: false, count: 2))
        #expect(store.marks(with: [])[day("2026-12-31")] == nil)
    }
}
