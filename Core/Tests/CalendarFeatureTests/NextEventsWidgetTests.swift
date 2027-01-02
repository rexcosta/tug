import AppKit
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import CalendarFeature

/// The card on the dashboard. It is Thursday, 14 January 2027, 14:20 in Lisbon.
@MainActor @Suite(.timeLimit(.minutes(2))) struct NextEventsWidgetTests {
    private final class Windows { var opened: [String] = [] }

    private let setup = CalendarSetup(), reminders = FakeReminders(), actions = FakeActions(), windows = Windows()
    private let dentist = OwnEvent(id: UUID(), title: "Dentist", notes: "", time: moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z"))

    private func widget(_ store: CalendarStore) -> NextEventsWidget { NextEventsWidget(calendar: store, reminders: reminders, actions: actions) }

    /// As high as the room in a card, and as wide as in the smallest one.
    private func draw(_ widget: NextEventsWidget) -> NSWindow {
        let window = WidgetWindow(id: widget.windowID ?? "none") { [windows] in windows.opened.append($0) }
        return TestSupport.draw(widget.content.environment(\.widgetWindow, window), size: NSSize(width: 292, height: 226))
    }

    // MARK: What there is to show

    /// Those that are only in Tug are there from the start. Alone, they would look like all there is.
    @Test func untilTheFirstAnswerItIsLoading() async {
        setup.mac.events = [macEvent("Review", days("2027-01-20"))]
        let store = setup.makeStore(), widget = widget(store)
        store.save(dentist)
        #expect(widget.state == .loading)
        await widget.refresh()
        #expect(widget.state == .ready && store.next.map(\.title) == ["Dentist", "Review"])
    }

    @Test func withoutEventsItSaysSo() async {
        let widget = widget(setup.makeStore())
        await widget.refresh()
        #expect(widget.state == .empty("No events in the next 60 days."))
    }

    /// The same words as in the window.
    @Test(arguments: [
        (CalendarAccess.notAsked, WidgetState.needsSetup("Tug can show the events of your Calendar app here, and never changes them.", button: "Allow Access…")),
        (.refused, .needsSetup("Tug can’t see your Calendar events.", button: "Open System Settings")), (.restricted, .empty("Tug can’t see your Calendar events.")),
    ])
    func withoutAccessItSaysWhatItNeeds(access: CalendarAccess, state: WidgetState) async {
        setup.mac.access = access
        let widget = widget(setup.makeStore())
        #expect(widget.state == state)
        await widget.refresh()
        #expect(widget.state == state && setup.mac.requests == 0)
    }

    @Test func itsButtonAsksForTheAccess() async {
        (setup.mac.access, setup.mac.events) = (.notAsked, [macEvent("Review", days("2027-01-20"))])
        let widget = widget(setup.makeStore())
        await widget.refresh()
        widget.setUp()
        await until { widget.state == .ready }
        #expect(setup.mac.requests == 1 && widget.state == .ready)
    }

    /// Without the line, the card would look as if nothing else is coming.
    @Test func withoutAccessThoseOfTugShowWithTheButton() async {
        (setup.mac.access, setup.mac.events) = (.notAsked, [macEvent("Review", days("2027-01-20"))])
        let store = setup.makeStore(), widget = widget(store)
        store.save(dentist)
        await widget.refresh()
        #expect(widget.state == .ready)
        let window = draw(widget)
        #expect(spoken(in: window).contains("Only events from Tug") && press("Dentist", in: window) && press("Allow Access…", in: window))
        await until { store.next.count == 2 }
        window.layoutIfNeeded()
        #expect(setup.mac.requests == 1 && press("Review", in: window) && !spoken(in: window).contains("Only events from Tug"))
    }

    /// Nobody can change it on a Mac that doesn't allow it.
    @Test(arguments: [(CalendarAccess.refused, true), (.restricted, false)]) func theLineHasAButtonOnlyWhenItHelps(access: CalendarAccess, hasButton: Bool) async {
        setup.mac.access = access
        let store = setup.makeStore()
        store.save(dentist)
        let texts = spoken(in: draw(widget(store)))
        #expect(texts.contains("Only events from Tug") && texts.contains("Open System Settings") == hasButton)
    }

    /// Nothing else changes then, because Tug reads nothing.
    @Test func whatIsOverLeavesTheCardAlsoWithoutAccess() async {
        setup.mac.access = .refused
        let store = setup.makeStore(), widget = widget(store)
        store.save(dentist)
        store.save(OwnEvent(id: UUID(), title: "Call", notes: "", time: moments("2027-01-14T14:00:00Z", "2027-01-14T14:30:00Z")))
        await widget.refresh()
        let window = draw(widget)
        #expect(press("Call", in: window))
        setup.now = at("2027-01-14T14:30:00Z")
        await widget.refresh()
        window.layoutIfNeeded()
        #expect(!press("Call", in: window) && press("Dentist", in: window))
    }

    // MARK: The rows

    @Test(arguments: [
        (macEvent("Review", moments("2027-01-14T16:00:00Z", "2027-01-14T17:00:00Z")), "Review, Today, 16:00 – 17:00 · Work"),
        (macEvent("Review", moments("2027-01-15T10:00:00Z", "2027-01-15T10:00:00Z")), "Review, Tomorrow, 10:00 · Work"),
        (macEvent("Garden\nparty", days("2027-01-21"), in: .home), "Garden party, Thursday 21 January, all day · Home"),
        (macEvent("Holiday", days("2027-01-11", "2027-01-22"), in: .home), "Holiday, 11 January – 22 January, all day · Home"),
    ])
    func aRowSaysWhatWhenAndWhere(event: MacEvent, row: String) async {
        setup.mac.events = [event]
        let widget = widget(setup.makeStore())
        await widget.refresh()
        #expect(press(row, in: draw(widget)))
    }

    @Test func oneWithAReminderHasTheAlarmClock() async {
        let store = setup.makeStore(), widget = widget(store)
        store.save(dentist)
        await widget.refresh()
        let window = draw(widget)
        #expect(press("Dentist, Today, 16:00 – 16:30 · Only in Tug", in: window))
        reminders.all = [Reminder(subject: ReminderSubject(dentist), dueAt: at("2027-01-14T15:50:00Z"), rule: ReminderRule(10, .minutes, .before))]
        window.layoutIfNeeded()
        #expect(press("Dentist, Reminder: \(reminderTime(at("2027-01-14T15:50:00Z"))), Today, 16:00 – 16:30 · Only in Tug", in: window))
    }

    /// The line at the bottom keeps its place, and the rows get the rest.
    @Test(arguments: [(CalendarAccess.full, "4 more"), (.refused, "5 more")]) func whatDoesNotFitIsCounted(access: CalendarAccess, more: String) async {
        setup.mac.access = access
        let store = setup.makeStore(), widget = widget(store)
        for number in 1...9 { store.save(OwnEvent(id: UUID(), title: "Event \(number)", notes: "", time: days("2027-01-2\(number)"))) }
        await widget.refresh()
        let window = draw(widget)
        #expect(press("Event 1", in: window) && press(more, in: window) && windows.opened == ["calendar", "calendar"])
        #expect(spoken(in: window).contains("Only events from Tug") == (access != .full))
    }

    // MARK: Clicks

    @Test func aClickOpensItInTheWindow() async {
        setup.mac.events = [macEvent("Review", days("2027-01-20"))]
        let store = setup.makeStore(), widget = widget(store)
        store.save(dentist)
        await widget.refresh()
        #expect(press("Review", in: draw(widget)) && windows.opened == ["calendar"])
        #expect(store.selected?.title == "Review" && store.chosenDay == day("2027-01-20"))
    }

    /// The same as in the list of the window. What the reminder keeps comes from what the dashboard has read: the window may have read nothing.
    @Test func aRightClickRemindsAndRunsActions() async throws {
        let gym = macEvent("Gym", moments("2027-01-15T18:00:00Z", "2027-01-15T19:00:00Z"), id: "B")
        setup.mac.events = [macEvent("Gym", moments("2027-01-11T18:00:00Z", "2027-01-11T19:00:00Z"), id: "A"), gym]
        actions.all = [Action(name: "Prepare", kind: .event, prompt: "")]
        let widget = widget(setup.makeStore())
        await widget.refresh()
        // The only row, which is at the top.
        let menu = try #require(menu(at: NSPoint(x: 146, y: 206), in: draw(widget)))
        #expect(menu.items.map(\.title) == ["Remind Me", "Run Action"])
        #expect(menu.choose("Remind Me", "1 Hour Before") && menu.choose("Run Action", "Prepare"))
        await until { reminders.all.count == 1 && actions.runs.count == 1 }
        #expect(reminders.all.map(\.subject) == [ReminderSubject(gym, among: setup.mac.events, in: calendar())] && actions.runs.map(\.title) == ["Gym"])
    }

    // MARK: On the dashboard

    /// Events come to their end, and no one tells Tug.
    @Test func itLooksEveryMinute() {
        let widget = widget(setup.makeStore())
        #expect(widget.refreshInterval == .seconds(60) && widget.isQuick && widget.problem == nil && widget.windowID == CalendarWindow.id)
        #expect(widget.title == "Next Events" && widget.symbol == "calendar")
    }

    /// What the person arranges will be saved under it.
    @Test func itsIDStays() { #expect(widget(setup.makeStore()).id == "calendar.next") }
}
