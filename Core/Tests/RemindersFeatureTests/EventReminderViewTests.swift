import AppKit
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import RemindersFeature

private let start = ReminderRule(0, .minutes, .before), minutesBefore = ReminderRule(10, .minutes, .before)
private let weekBefore = ReminderRule(1, .weeks, .before), monthAfter = ReminderRule(1, .months, .after)

/// It is 10 January 2027, 12:00 in Lisbon. The event is on the 14th, from 16:00 to 16:30.
@MainActor @Suite struct EventReminderViewTests {
    private let scheduler = FakeScheduler(), clock = Clock()
    private let store: ReminderStore

    init() {
        clock.now = at("2027-01-10T12:00:00Z")
        store = ReminderStore(scheduler: scheduler, storage: MemoryStorage(), now: { [clock] in clock.now }, calendar: { calendar() })
    }

    // MARK: The panel

    @Test func aRowSaysWhatTheReminderIs() {
        func detail(_ subject: ReminderSubject, _ rule: ReminderRule? = nil, isOffRule: Bool = false, on due: String = "2027-01-14") -> String {
            Reminder(subject: subject, dueAt: at("\(due)T09:00:00Z"), rule: rule, isOffRule: isOffRule).detail(in: calendar())
        }
        #expect(detail(.event(), minutesBefore) == "10 minutes before" && detail(.event(), start) == "When it starts")
        #expect(detail(.event(), ReminderRule(2, .hours, .after)) == "2 hours after")
        // The day is another one then, so it says which.
        #expect(detail(.event(), monthAfter, on: "2027-02-14") == "1 month after 14 January")
        #expect(detail(.event(days("2026-12-20", "2026-12-21")), monthAfter, on: "2027-01-21") == "1 month after 21 December 2026")
        #expect(detail(.event(days("2027-01-14")), start) == "On the day")

        #expect(detail(.event(), minutesBefore, isOffRule: true) == "On 14 January at 16:00")
        #expect(detail(.event(days("2027-01-14")), monthAfter, isOffRule: true) == "On 14 January, all day")
        #expect(detail(.event()) == "On 14 January at 16:00")

        let others = [ReminderSubject.pr(1), .repository, .aNote, .newsItem, .workItem].map { detail($0) }
        #expect(others == ["PR 1", "Repository of your-org", "Note", "Example", "Crash when saving a draft offline"])
    }

    private func panel(_ tab: RemindersPanel.Tab = .upcoming) -> NSWindow {
        draw(RemindersPanel(reminders: store, tab: tab, noteTitle: { _ in nil }, show: { _ in }, close: {}))
    }

    @Test func aStoppedOneHasOnlyDelete() async {
        await store.add([monthAfter], to: .macEvent())
        let window = panel()
        #expect(menuCount(in: window) == 1 && !spoken(in: window).contains { $0.contains("Not in Calendar anymore") })

        await store.apply([ReminderSubject.macEvent().id: .missing])
        window.layoutIfNeeded()
        #expect(menuCount(in: window) == 0 && spoken(in: window).contains("Dentist, 1 month after 14 January, Not in Calendar anymore"))
        #expect(press("Delete the reminder for Dentist", in: window))
        await until { store.all.isEmpty }
        #expect(store.all.isEmpty)
    }

    /// VoiceOver goes from button to button. An event can have several reminders, and the history can have several of anything.
    @Test func eachButtonSaysWhichReminderItIsFor() async throws {
        await store.add([minutesBefore, monthAfter], to: .event())
        await store.set(.pr(1), at: at("2027-01-14T15:00:00Z"))
        clock.now = at("2027-01-14T15:51:00Z")
        await store.sync()
        await store.snooze(try #require(store.history.first).id)
        await store.set(.pr(1), .in3Hours)

        let offRule = reminderTime(at("2027-01-14T16:51:00Z")), upcoming = ["Dentist, \(offRule)", "app-ios #1", "Dentist, 1 month after 14 January"]
        let window = panel()
        #expect(menuNames(in: window) == upcoming.map { "Change the reminder for \($0)" })
        #expect(spoken(in: window).filter { $0.hasPrefix("Delete") } == upcoming.map { "Delete the reminder for \($0)" })
        #expect(press("Delete the reminder for Dentist, 1 month after", in: window))
        await until { store.upcoming.count == 2 }
        #expect(store.upcoming.map(\.dueAt) == [at("2027-01-14T16:51:00Z"), at("2027-01-14T18:51:00Z")])

        clock.now = at("2027-01-14T19:00:00Z")
        await store.sync()
        let times = ["18:51", "16:51", "15:00"].map { reminderTime(at("2027-01-14T\($0):00Z")) }
        #expect(menuNames(in: panel(.history)) == zip(["app-ios #1", "Dentist", "app-ios #1"], times).map { "Remind again about \($0), \($1)" })
    }

    // MARK: The times

    /// As in the menu of Change.
    private func times(_ event: ReminderSubject, replacing entry: Reminder.ID? = nil) -> NSWindow {
        draw(VStack { EventReminderTimes(reminders: store, event: event, replacing: entry) })
    }

    @Test func anEventHasTimesOfItsOwn() async throws {
        await store.add([minutesBefore], to: .event())
        let entry = try #require(store.all.first?.id), window = times(.event(), replacing: entry)
        #expect(Set(spoken(in: window)).isSuperset(of: [
            "When It Starts", "10 Minutes Before", "1 Hour Before", "1 Day Before", "1 Week Before", "1 Day After", "1 Week After", "1 Month After", "Custom…",
        ]))
        // It takes the place of the one that is changed. The time of the other is over.
        #expect(!press("1 Week Before", in: window) && press("1 Month After", in: window))
        await until { store.all.map(\.rule) == [monthAfter] }
        #expect(store.all.map(\.rule) == [monthAfter] && !spoken(in: times(.event(days("2027-01-14")))).contains("10 Minutes Before"))
    }

    // MARK: A rule of their own

    @Test func theNumberGoesFrom0To999() {
        func rule(_ amount: String) -> ReminderRule? {
            var draft = RuleDraft(weekBefore)
            draft.amount = amount
            return draft.rule
        }
        #expect(RuleDraft(monthAfter).rule == monthAfter && rule("2") == ReminderRule(2, .weeks, .before) && rule(" 999 ") == ReminderRule(999, .weeks, .before))
        #expect(rule("0") == start)
        #expect(["", " ", "1000", "-1", "1.5", "two"].allSatisfy { rule($0) == nil })
    }

    private func sheet() throws -> (window: NSWindow, amount: NSTextField) {
        let window = draw(CustomReminderSheet(reminders: store, request: try #require(store.customizing)))
        return (window, try #require(views(NSTextField.self, in: window.contentView).first { $0.isEditable }))
    }

    /// Writes this in place of what is in the field, as a person does.
    private func write(_ text: String, in field: NSTextField, _ window: NSWindow) {
        #expect(window.makeFirstResponder(field))
        let editor = window.firstResponder as? NSTextView
        editor?.insertText(text, replacementRange: NSRange(location: 0, length: editor?.string.count ?? 0))
        window.layoutIfNeeded()
    }

    /// The event is in 20 days. The sheet starts with the rule that the reminder has.
    @Test func aRuleOfTheirOwn() async throws {
        let event = ReminderSubject.event(moments("2027-01-30T16:00:00Z", "2027-01-30T16:30:00Z"))
        await store.add([weekBefore], to: event)
        #expect(press("Custom…", in: times(event, replacing: store.all.first?.id)))
        let (window, amount) = try sheet()
        #expect(amount.stringValue == "1" && spoken(in: window).contains("Remind Me About Dentist"))
        #expect(views(NSDatePicker.self, in: window.contentView).isEmpty)

        // Three weeks before is over.
        for (text, line) in [("", "Enter a number from 0 to 999."), ("1000", "Enter a number from 0 to 999."), ("3", "That time is already over.")] {
            write(text, in: amount, window)
            #expect(spoken(in: window).contains(line) && !press("Set Reminder", in: window), "\(text)")
        }
        write("2", in: amount, window)
        #expect(press("Set Reminder", in: window))
        await until { store.all.map(\.rule) == [ReminderRule(2, .weeks, .before)] }
        #expect(store.all.map(\.rule) == [ReminderRule(2, .weeks, .before)] && store.all.map(\.dueAt) == [at("2027-01-16T16:00:00Z")])
    }

    /// "Remind Again" counts from now, as for everything else. The others of the event stay, so it doesn't start with the time of one of them.
    @Test func remindingAgainHasTheOtherSheet() async throws {
        await store.add([monthAfter], to: .event())
        store.customize(.event())
        let window = try sheet().window
        #expect(spoken(in: window).contains("After a while") && views(NSDatePicker.self, in: window.contentView).isEmpty)
    }
}
