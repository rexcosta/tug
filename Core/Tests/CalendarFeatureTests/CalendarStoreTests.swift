import Foundation
import Shared
import Testing
import TestSupport
@testable import CalendarFeature

@MainActor @Suite struct CalendarStoreTests {
    private let setup = CalendarSetup()

    /// Saves them, and goes back to today with nothing selected, as in a window that was just opened.
    private func store(_ events: (String, EventTime)...) -> CalendarStore {
        let store = setup.makeStore()
        for (title, time) in events { store.save(OwnEvent(id: UUID(), title: title, notes: "", time: time)) }
        store.leave()
        return store
    }

    @Test func itOpensToday() {
        let store = store()
        #expect(store.today == day("2027-01-14") && store.chosenDay == store.today && store.selected == nil && store.list == ["2027-01-14"])
        #expect(store.month.weeks.count == 5 && store.month.weeks[0][0] == day("2026-12-28"))
    }

    @Test func theListHas60Days() {
        let store = store(("Yesterday", days("2027-01-13")), ("Last", days("2027-03-14")), ("Too late", days("2027-03-15")))
        #expect(store.list == ["2027-01-14", "2027-03-14 Last"])
        store.choose(day("2027-01-15"))
        #expect(store.list == ["2027-01-15", "2027-03-14 Last", "2027-03-15 Too late"])
    }

    @Test func savingGoesToTheEvent() {
        let store = store(), new = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-20", "2027-01-21"))
        store.save(new)
        #expect(store.chosenDay == day("2027-01-20") && store.selection == .event(.own(new.id), on: day("2027-01-20")))
        #expect(store.selected?.title == "Dentist" && store.today == day("2027-01-14"))
    }

    /// So that a reminder a month later can come for something that is over already.
    @Test func aPastDayIsFine() {
        let store = store()
        store.save(OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-07")))
        #expect(store.chosenDay == day("2027-01-07") && store.selected?.title == "Dentist" && store.list == ["2027-01-07 Dentist"])
    }

    /// From the menu, when the window was closed for days.
    @Test func aNewEventIsOnTheChosenDay() throws {
        let store = store()
        setup.now = at("2027-01-17T09:10:00Z")
        store.newEvent()
        #expect(try #require(store.editing).event.time == moments("2027-01-17T10:00:00Z", "2027-01-17T11:00:00Z"))
        store.editing = nil
        store.choose(day("2027-01-20"))
        store.newEvent()
        #expect(try #require(store.editing).event.time == moments("2027-01-20T10:00:00Z", "2027-01-20T11:00:00Z"))
    }

    /// The menu is there too while the sheet is open.
    @Test func anOpenSheetKeepsWhatIsInIt() {
        let store = store(), dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-20"))
        store.edit(dentist)
        store.newEvent()
        #expect(store.editing?.id == dentist.id)
    }

    @Test func monthsKeepTheDay() {
        let store = store()
        store.choose(day("2027-01-31"))
        store.move(months: 1)
        #expect(store.chosenDay == day("2027-02-28") && store.month.weeks[0][0] == day("2027-02-01"))
        store.move(months: -1)
        #expect(store.chosenDay == day("2027-01-28"))
        store.goToToday()
        #expect(store.chosenDay == day("2027-01-14"))
    }

    /// With the arrow keys, the list would jump at each step.
    @Test func theDayAndTheRightSideAreApart() throws {
        let store = store(("Dentist", days("2027-02-20"))), row = try #require(store.days.last?.rows.first)
        store.selection = .event(row.event.id, on: day("2027-02-20"))
        #expect(store.chosenDay == day("2027-01-14") && store.month.weeks[0][0] == day("2026-12-28"))
        store.choose(day("2027-03-01"))
        #expect(store.selected?.title == "Dentist" && store.list == ["2027-03-01"])
    }

    @Test func theDayGoesOnAtMidnight() {
        let store = store()
        setup.now = at("2027-01-15T00:00:01Z")
        store.timeChanged()
        #expect(store.today == day("2027-01-15") && store.chosenDay == store.today)
        store.choose(day("2027-01-20"))
        setup.now = at("2027-01-16T00:00:01Z")
        store.timeChanged()
        #expect(store.today == day("2027-01-16") && store.chosenDay == day("2027-01-20"))
    }

    /// 14 January at 23:00 in Lisbon is the 15th in Tokyo. A whole day stays where it is.
    @Test func anotherTimeZoneMovesWhatHasATime() {
        let store = store(("Call", moments("2027-01-14T23:00:00Z", "2027-01-14T23:30:00Z")), ("Holiday", days("2027-01-14")))
        #expect(store.list == ["2027-01-14 Holiday", "2027-01-14 Call"])
        setup.calendar = calendar(in: "Asia/Tokyo")
        store.timeChanged()
        #expect(store.list == ["2027-01-14 Holiday", "2027-01-15 Call"])
    }

    @Test func closingForgetsTheSelection() {
        let store = store(), dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-20"))
        store.save(dentist)
        store.edit(dentist)
        store.deleting = dentist
        store.leave()
        #expect(store.chosenDay == day("2027-01-14") && store.selection == nil && store.editing == nil && store.deleting == nil)
    }
}
