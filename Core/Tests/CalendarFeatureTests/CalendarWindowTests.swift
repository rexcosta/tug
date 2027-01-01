import AppKit
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import CalendarFeature

/// Shows the window until it is closed.
@MainActor @Observable private final class Switch { var isOpen = true }
private struct Host: View {
    let isOn: Switch
    let calendar: CalendarStore

    var body: some View { if isOn.isOpen { CalendarWindow(calendar: calendar, others: OtherFeatures()) } }
}

@MainActor @Suite(.timeLimit(.minutes(2))) struct CalendarWindowTests {
    private let setup = CalendarSetup()
    private let standup = macEvent("Team standup", place: "Room 4", notes: "Say what is next.")

    private func draw(_ calendar: CalendarStore) -> NSWindow {
        TestSupport.draw(CalendarWindow(calendar: calendar, others: OtherFeatures()), size: NSSize(width: 1040, height: 720))
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyTheStore() async throws {
        setup.mac.events = [standup, macEvent("Design review", moments("2027-01-20T15:00:00Z", "2027-01-20T16:00:00Z"))]
        let store = setup.makeStore(), window = draw(store)
        await until { !store.isWaiting }
        window.layoutIfNeeded()
        #expect(setup.mac.reads.count == 1)
        let list = spoken(in: window)
        #expect(list.contains("09:30, Team standup, until 09:45, Work"))
        #expect(list.contains("Until 14 March. Choose a later day to see more.") && list.contains("Nothing Selected"))

        store.selection = .event(try #require(store.days.first?.rows.first).event.id, on: day("2027-01-14"))
        window.layoutIfNeeded()
        let page = spoken(in: window)
        #expect(Set(page).isSuperset(of: ["Today, 09:30 – 09:45", "Room 4", "Say what is next."]) && !page.contains("Nothing Selected"))
    }

    @Test func itAsksForAccess() async {
        (setup.mac.access, setup.mac.events) = (.notAsked, [standup])
        let store = setup.makeStore(), window = draw(store)
        #expect(press("Allow Access…", in: window))
        await until { store.list == ["2027-01-14 Team standup"] }
        window.layoutIfNeeded()
        #expect(setup.mac.requests == 1 && store.list == ["2027-01-14 Team standup"] && !press("Allow Access…", in: window))
    }

    /// A long text can ask for a window higher than a screen. macOS makes the window as high as it says.
    @Test(arguments: [CalendarAccess.notAsked, .refused, .restricted, .full]) func itFitsInASmallWindow(access: CalendarAccess) async {
        setup.mac.access = access
        setup.mac.events = [standup]
        setup.storage.write(["{}"], as: "events", to: "events.json")
        // Six weeks, the most that a month has.
        let store = setup.makeStore(), size = NSSize(width: 720, height: 440)
        store.choose(day("2027-05-14"))
        let window = TestSupport.draw(CalendarWindow(calendar: store, others: OtherFeatures()), size: size)
        await until { !store.isWaiting }
        window.layoutIfNeeded()
        #expect(window.contentRect(forFrameRect: window.frame).size == size)
    }

    /// The person would miss one otherwise, and not know it.
    @Test func itSaysHowManyEventsTugCanNotRead() {
        func said() -> String? { spoken(in: draw(setup.makeStore())).first { $0.hasSuffix("can’t be read") } }
        #expect(said() == nil)
        setup.storage.write(["{}"], as: "events", to: "events.json")
        #expect(said() == "1 event in events.json can’t be read")
    }

    /// Nobody knows yet whether the day is free.
    @Test func whileItReadsItSaysSo() async {
        let gate = Gate()
        setup.mac.beforeAnswer = { await gate.pass() }
        let store = setup.makeStore(), window = draw(store)
        await gate.waitForArrival()
        window.layoutIfNeeded()
        #expect(spoken(in: window).contains("Reading your calendar…") && !spoken(in: window).contains("No events"))
        await gate.open()
        await until { !store.isWaiting }
        window.layoutIfNeeded()
        #expect(!spoken(in: window).contains("Reading your calendar…") && spoken(in: window).contains("No events"))
    }

    @Test func aClickOnADayChoosesIt() async throws {
        setup.mac.events = [standup, macEvent("Design review", days("2027-01-20")), macEvent("Lunch", days("2027-01-20"))]
        let store = setup.makeStore(), window = draw(store)
        await until { !store.isWaiting }
        store.selection = .event(try #require(store.days.first?.rows.first).event.id, on: day("2027-01-14"))
        window.layoutIfNeeded()
        #expect(press("Wednesday 20 January, 2 events", in: window) && store.chosenDay == day("2027-01-20"))
        #expect(store.selected?.title == "Team standup")
        window.layoutIfNeeded()
        #expect(press("Today", in: window) && store.chosenDay == day("2027-01-14"))
        #expect(press("Next Month", in: window) && store.chosenDay == day("2027-02-14"))
        #expect(press("Previous Month", in: window) && store.chosenDay == day("2027-01-14"))

        for _ in 1...4 { #expect(press("Next Month", in: window)) }
        await until { !store.isWaiting }
        window.layoutIfNeeded()
        #expect(store.chosenDay == day("2027-05-14") && spoken(in: window).contains("Today, 09:30 – 09:45"))
    }

    /// With thousands of events, that would be half of the time of a click. The list asks for all reminders each time.
    @Test func aSelectionDoesNotWorkOutTheListAgain() async throws {
        setup.mac.events = [standup, macEvent("Design review", moments("2027-01-14T15:00:00Z", "2027-01-14T16:00:00Z"))]
        let store = await setup.openStore(), reminders = FakeReminders()
        let window = TestSupport.draw(DayList(others: OtherFeatures(reminders: reminders)).environment(store)), looks = reminders.looks
        let table = try #require(views(NSTableView.self, in: window.contentView).first)
        // The first row says which day it is.
        for (index, row) in store.days[0].rows.enumerated() {
            store.selection = .event(row.event.id, on: day("2027-01-14"))
            window.layoutIfNeeded()
            #expect(table.selectedRow == index + 1)
        }
        #expect(looks > 0 && reminders.looks == looks)
        store.choose(day("2027-01-15"))
        window.layoutIfNeeded()
        #expect(reminders.looks > looks)
    }

    /// When the Mac wakes up, the window can be there before macOS says that a new day began.
    @Test func itStartsWithTodayEachTime() async {
        let store = setup.makeStore(), isOn = Switch()
        setup.now = at("2027-01-15T08:00:00Z")
        let window = TestSupport.draw(Host(isOn: isOn, calendar: store))
        await until { !store.isWaiting }
        #expect(store.today == day("2027-01-15") && store.chosenDay == day("2027-01-15"))

        store.choose(day("2027-01-20"))
        isOn.isOpen = false
        await until { store.chosenDay == store.today }
        #expect(store.chosenDay == day("2027-01-15"))
        withExtendedLifetime(window) {}
    }

    /// Tug follows all changes from its start on, such as that the person allowed it in System Settings.
    @Test func itReadsAgainWhenSomethingChanges() async {
        (setup.mac.access, setup.mac.events) = (.refused, [standup])
        let store = setup.makeStore(), window = draw(store), center = NotificationCenter()
        let following = Task { await store.follow(FakeReminders(), center: center) { _ = try? await Task.sleep(for: $0) } }
        await until { setup.mac.isFollowed }
        setup.mac.access = .full
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await until { store.list == ["2027-01-14 Team standup"] }
        #expect(store.list == ["2027-01-14 Team standup"])
        following.cancel()
        await following.value
        withExtendedLifetime(window) {}
    }

    @Test func theChooserHidesACalendar() async {
        let store = await setup.openStore(), window = TestSupport.draw(CalendarChooser(calendar: store))
        #expect(spoken(in: window).filter { $0 != "Untitled" && Int($0) == nil } == ["Example Mail", "Work", "iCloud", "Home", "Only in Tug"])
        #expect(press("Work", in: window) && store.isHidden(.work) && !store.isHidden(.home) && !store.hidesOwn && store.hidesSomething)
        #expect(press("Work", in: window) && !store.hidesSomething)
        #expect(press("Only in Tug", in: window) && store.hidesOwn && store.hidesSomething)
    }

    @Test func deletingAsksFirst() async throws {
        let store = await setup.openStore(), dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-14"))
        store.save(dentist)
        let page = TestSupport.draw(EventPage(others: OtherFeatures()).environment(store))
        #expect(press("Delete…", in: page) && store.deleting == dentist && store.list == ["2027-01-14 Dentist"])
        #expect(press("Edit…", in: page) && store.editing == EventDraft(dentist, now: setup.now, in: calendar()))
    }

    /// Tug never changes those.
    @Test func anEventOfCalendarHasNoButtons() async throws {
        setup.mac.events = [standup]
        let store = await setup.openStore()
        store.selection = .event(try #require(store.days.first?.rows.first).event.id, on: day("2027-01-14"))
        let page = TestSupport.draw(EventPage(others: OtherFeatures()).environment(store))
        #expect(spoken(in: page).contains("Team standup") && !press("Edit…", in: page) && !press("Delete…", in: page))
    }

    @Test func theSheetNeedsOnlyTheStore() async throws {
        let store = await setup.openStore()
        store.choose(day("2027-01-20"))
        store.newEvent()
        let sheet = TestSupport.draw(EventSheet(draft: try #require(store.editing), reminders: FakeReminders()).environment(store))
        #expect(press("Cancel", in: sheet) && store.list == ["2027-01-20"])
        #expect(press("Create", in: sheet))
        await until { store.selected != nil }
        #expect(store.list == ["2027-01-20 New Event"] && store.selected?.title == "New Event")

        var draft = EventDraft(try #require(store.selected.flatMap(store.own)), now: setup.now, in: calendar())
        draft.title = "Dentist"
        let changing = TestSupport.draw(EventSheet(draft: draft, reminders: FakeReminders()).environment(store))
        #expect(!press("Create", in: changing) && press("Save", in: changing))
        await until { store.selected?.title == "Dentist" }
        #expect(store.list == ["2027-01-20 Dentist"])
    }

    /// For a new event on 20 January from 10:00 to 11:00. The day comes first, as in most countries.
    private func sheet(_ store: CalendarStore, cursorIn date: Int) throws -> NSWindow {
        store.choose(day("2027-01-20"))
        store.newEvent()
        let view = EventSheet(draft: try #require(store.editing), reminders: FakeReminders()).environment(store)
            .environment(\.locale, Locale(identifier: "en_GB"))
        let sheet = TestSupport.draw(view), dates = views(NSDatePicker.self, in: sheet.contentView)
        #expect(dates.count == 2 && sheet.makeFirstResponder(dates[date]))
        return sheet
    }

    /// After the 2 for the day and before the 2 for the month, the end is before the start.
    @Test func theEndCanBeTypedDayFirst() async throws {
        let store = await setup.openStore(), sheet = try sheet(store, cursorIn: 1)
        await type("2\t2\t", in: sheet)
        #expect(press("Create", in: sheet))
        await until { store.selected != nil }
        #expect(store.selected?.time == moments("2027-01-20T10:00:00Z", "2027-02-02T11:00:00Z"))
    }

    /// A date field keeps a 2 for a moment, because it could become a 20.
    @Test func whatWasJustTypedCounts() async throws {
        let store = await setup.openStore(), sheet = try sheet(store, cursorIn: 0)
        await type("2", in: sheet)
        #expect(press("Create", in: sheet))
        await until { store.selected != nil }
        #expect(store.selected?.time == moments("2027-01-02T10:00:00Z", "2027-01-02T11:00:00Z"))
    }

    /// Also when it is so only with the last digit.
    @Test func anEndBeforeTheStartIsNotSaved() async throws {
        let store = await setup.openStore(), sheet = try sheet(store, cursorIn: 1)
        #expect(spoken(in: sheet).contains("Only in Tug. It never shows in Calendar."))
        await type("2", in: sheet)
        _ = press("Create", in: sheet)
        await until { spoken(in: sheet).contains("The end is before the start.") }
        #expect(spoken(in: sheet).contains("The end is before the start.") && !press("Create", in: sheet) && store.list == ["2027-01-20"])
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(CalendarWindow.id == "calendar") }
}
