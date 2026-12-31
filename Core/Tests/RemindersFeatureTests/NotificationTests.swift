import Foundation
import Shared
import Testing
import TestSupport
import UserNotifications
@testable import RemindersFeature

private let soon = at("2026-10-23T13:00:00Z")

@Suite struct NotificationTests {
    /// Notifications that wait in macOS have these names. With other ones, their buttons and a click on them do nothing after an update of Tug.
    @Test func theNamesInANotificationStay() throws {
        let request = try NotificationScheduler.request(for: Reminder(subject: .pr(1), dueAt: soon))
        #expect(request.identifier == "your-org/app-ios#1@1792760400" && request.content.userInfo["subject"] is Data)
        let buttons = Dictionary(uniqueKeysWithValues: NotificationScheduler.categories.map { ($0.identifier, $0.actions.map(\.identifier)) })
        #expect(buttons == ["reminder": ["open-in-browser", "snooze"], "note-reminder": ["snooze"]])
    }

    @Test(arguments: [
        (ReminderSubject.pr(1), "Look at app-ios #1", "PR 1", "reminder"),
        (.repository, "Look at app-ios", "your-org/app-ios", "reminder"),
        (.aNote, "Look at Release checklist", "A note in Tug", "note-reminder"),
        (.newsItem, "Look at Item 7", "Example", "note-reminder"),
        (.workItem, "Look at TEAM-431", "Crash when saving a draft offline", "reminder"),
    ])
    func aNotificationSaysWhatItIsAbout(subject: ReminderSubject, title: String, body: String, buttons: String) throws {
        let request = try NotificationScheduler.request(for: Reminder(subject: subject, dueAt: soon))
        #expect(request.content.title == title && request.content.body == body && request.content.categoryIdentifier == buttons)
        // For a click on it.
        #expect(NotificationScheduler.subject(of: request) == subject)
    }

    @Test(arguments: [
        (ReminderRule(0, .minutes, .before), "Starts now, at 16:00"), (.init(0, .minutes, .after), "Ends now, at 16:30"),
        (.init(10, .minutes, .before), "Starts in 10 minutes, at 16:00"), (.init(1, .hours, .before), "Starts in 1 hour, at 16:00"),
        (.init(1, .days, .before), "Starts on 14 January at 16:00"), (.init(2, .months, .before), "Starts on 14 January 2027 at 16:00"),
        (.init(1, .months, .after), "You did this a month ago, on 14 January"), (.init(1, .weeks, .after), "You did this a week ago, on 14 January"),
        (.init(3, .days, .after), "You did this 3 days ago, on 14 January"), (.init(1, .hours, .after), "You did this an hour ago, on 14 January"),
        (.init(1, .minutes, .after), "You did this a minute ago, on 14 January"),
    ])
    func anEventSaysWhenItIs(rule: ReminderRule, body: String) throws { try check(rule, says: body) }

    @Test func aWholeDaySaysSo() throws {
        let day = days("2027-01-20"), both = days("2027-01-21", "2027-01-22")
        for rule in [ReminderRule(0, .minutes, .before), .init(0, .minutes, .after), .init(10, .minutes, .before), .init(1, .weeks, .before)] {
            try check(rule, of: day, says: "20 January, all day")
            try check(rule, of: both, says: "21 January – 22 January, all day")
        }
        try check(.init(1, .weeks, .after), of: both, says: "You did this a week ago, on 22 January")
        try check(.init(0, .minutes, .before), of: day, at: "2027-01-20T10:00:00Z", says: "20 January, all day")
    }

    /// Put off, or at once: "in 10 minutes" isn't true any more.
    @Test func offItsRuleItSaysTheDay() throws {
        try check(.init(1, .weeks, .before), at: "2027-01-14T13:00:00Z", says: "Starts on 14 January at 16:00")
        try check(.init(10, .minutes, .before), at: "2027-01-14T16:50:00Z", says: "Started on 14 January at 16:00")
        try check(.init(0, .minutes, .after), at: "2027-01-14T17:30:00Z", says: "You did this on 14 January")
        try check(.init(1, .months, .after), at: "2027-02-14T10:00:00Z", says: "You did this on 14 January")
    }

    /// The time is that of the Mac.
    @Test func anEventSaysTheTimeOfTheMac() throws {
        let reminder = Reminder(subject: .event(), dueAt: at("2027-01-14T15:50:00Z"), rule: .init(10, .minutes, .before))
        #expect(try NotificationScheduler.request(for: reminder, in: calendar(in: "Asia/Tokyo")).content.body == "Starts in 10 minutes, at 01:00")
    }

    /// `at`: when it comes, if not at the time of its rule.
    private func check(_ rule: ReminderRule, of time: EventTime? = nil, at date: String? = nil, says body: String) throws {
        let subject = time.map { ReminderSubject.event($0) } ?? .event(), due = date.map(at) ?? rule.date(for: subject.event!.time, in: calendar())
        let request = try NotificationScheduler.request(for: Reminder(subject: subject, dueAt: due, rule: rule, isOffRule: date != nil), in: calendar())
        #expect(request.content.body == body)
        #expect(request.content.title == "Dentist" && request.content.categoryIdentifier == "note-reminder")
        #expect(NotificationScheduler.subject(of: request) == subject)
    }

    /// Also when the Mac changes its time zone meanwhile.
    @Test func aNotificationComesAtItsMoment() {
        let trigger = NotificationScheduler.trigger(at: soon)
        #expect(trigger.dateComponents.timeZone == .gmt && trigger.dateComponents.date == soon && !trigger.repeats)
    }
}
