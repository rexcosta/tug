import AppKit
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import CalendarFeature

/// Has the person's actions, and writes down what it is asked for.
@MainActor final class FakeActions: ActionRunning {
    struct Run: Equatable {
        let action: String
        let title: String?
    }

    var all: [Action] = []
    private(set) var runs: [Run] = []
    private(set) var folders: [ActionFolder] = []

    func actions(of kind: Action.Kind) -> [Action] { all.filter { $0.kind == kind } }
    func run(_ action: Action, on target: ActionTarget) async { runs.append(Run(action: action.name, title: try? await target.values([])[.eventTitle])) }
    func newAction(of kind: Action.Kind) {}
    func chooseFolder(for place: ActionFolder) async -> URL? {
        folders.append(place)
        return nil
    }
}

@MainActor @Suite struct EventActionTests {
    private let setup = CalendarSetup(), reminders = FakeReminders(), actions = FakeActions()

    // MARK: What a prompt gets

    /// The same in each country, because Claude reads it.
    @Test(arguments: [
        (moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z"), "2027-01-14 16:00 to 16:30"),
        (moments("2027-01-14T22:00:00Z", "2027-01-15T02:00:00Z"), "2027-01-14 22:00 to 2027-01-15 02:00"),
        (moments("2027-01-14T22:00:00Z", "2027-01-15T00:00:00Z"), "2027-01-14 22:00 to 2027-01-15 00:00"),
        (moments("2027-01-14T09:05:00Z", "2027-01-14T09:05:00Z"), "2027-01-14 09:05"),
        (days("2027-01-14"), "2027-01-14, all day"), (days("2027-01-21", "2027-01-22"), "2027-01-21 to 2027-01-22, all day"),
    ])
    func anEventActionGetsItsValues(time: EventTime, text: String) async throws {
        let event = CalendarEvent(macEvent("Dentist", time, place: "Main Street 12", notes: "Bring the old card."))
        let target = ActionTarget.event(event, in: calendar())
        #expect(target.kind == .event && target.folder == .events)
        #expect(try await target.values([]) == [
            .eventTitle: "Dentist", .eventTime: text, .eventPlace: "Main Street 12", .eventNotes: "Bring the old card.",
        ])
    }

    /// In the time zone of the Mac, as in the window.
    @Test func theTimeIsThatOfTheMac() async throws {
        let event = CalendarEvent(OwnEvent(id: UUID(), title: "Call", notes: "", time: moments("2027-01-14T03:00:00Z", "2027-01-14T04:00:00Z")))
        let values = try await ActionTarget.event(event, in: calendar(in: "America/New_York")).values([])
        #expect(values[.eventTime] == "2027-01-13 22:00 to 23:00" && values[.eventPlace] == nil && values[.eventNotes] == "")
    }

    @Test func longNotesAreCutAtTheirEnd() async throws {
        let text = String(repeating: "a", count: 100_000), event = CalendarEvent(macEvent(notes: text + "b"))
        #expect(try await ActionTarget.event(event, in: calendar()).values([])[.eventNotes] == text)
    }

    // MARK: Where the actions are

    private var others: OtherFeatures { OtherFeatures(reminders: reminders, actions: actions, noteTitle: { _ in nil }, show: { _ in }) }

    /// Also for those of the Calendar app: Tug doesn't change them there.
    @Test func aRightClickRunsAnAction() async {
        setup.mac.events = [macEvent("Review", moments("2027-01-14T10:00:00Z", "2027-01-14T11:00:00Z"))]
        let store = await setup.openStore()
        store.save(OwnEvent(id: UUID(), title: "Dentist", notes: "", time: moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z")))
        actions.all = [Action(name: "Prepare", kind: .event, prompt: ""), Action(name: "Sum Up", kind: .news, prompt: "")]
        reminders.all = [Reminder(subject: .aNote, dueAt: at("2027-01-20T09:00:00Z")), Reminder(subject: .macEvent(), dueAt: at("2027-02-14T09:00:00Z"))]
        let menus = rowMenus(in: draw(DayList(others: others).environment(store), size: NSSize(width: 340, height: 900)))
        #expect(menus.map { $0.items.map(\.title) } == [["Remind Me", "Run Action"], ["Remind Me", "Run Action", "", "Edit…", "Delete…"], ["Show"]])
        guard menus.count == 3 else { return }
        #expect(menus[0].choose("Run Action", "Prepare") && menus[1].choose("Run Action", "Prepare") && !menus[0].choose("Run Action", "Sum Up"))
        await until { actions.runs.count == 2 }
        #expect(Set(actions.runs.map(\.title)) == ["Review", "Dentist"])
    }

    /// A menu has no name until its window is on the screen. One more is for the reminders.
    @Test func theRightSideHasThemForEachEvent() async {
        let review = macEvent("Review", moments("2027-01-14T10:00:00Z", "2027-01-14T11:00:00Z"))
        setup.mac.events = [review]
        let store = await setup.openStore(), window = draw(EventPage(others: others).environment(store))
        store.selection = .event(review.eventID, on: day("2027-01-14"))
        window.layoutIfNeeded()
        #expect(menuCount(in: window) == 2)
        store.save(OwnEvent(id: UUID(), title: "Dentist", notes: "", time: days("2027-01-14")))
        window.layoutIfNeeded()
        #expect(menuCount(in: window) == 2 && press("Edit…", in: window))
        // Nothing that Tug can't find, and nothing else that has a reminder.
        reminders.all = [Reminder(subject: .macEvent(), dueAt: at("2027-02-14T09:00:00Z")), Reminder(subject: .aNote, dueAt: at("2027-01-20T09:00:00Z"))]
        for reminder in reminders.all {
            store.selection = .reminder(reminder.id)
            window.layoutIfNeeded()
            #expect(menuCount(in: window) == 0)
        }
    }
}
