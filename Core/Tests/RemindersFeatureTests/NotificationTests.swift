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

    /// Also when the Mac changes its time zone meanwhile.
    @Test func aNotificationComesAtItsMoment() {
        let trigger = NotificationScheduler.trigger(at: soon)
        #expect(trigger.dateComponents.timeZone == .gmt && trigger.dateComponents.date == soon && !trigger.repeats)
    }
}
