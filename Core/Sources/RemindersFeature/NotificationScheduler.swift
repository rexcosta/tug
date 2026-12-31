import Foundation
import Shared
import UserNotifications

/// Shows reminders as macOS notifications, which also come while the app is closed.
public struct NotificationScheduler: ReminderScheduler {
    static let category = "reminder"
    /// Without "Open in Browser": a note and an event have nothing to open there, and for a news item a click does it. The
    /// value is older than news, and notifications that wait in macOS have it.
    static let snoozeCategory = "note-reminder"
    public static let openInBrowser = "open-in-browser"
    public static let snooze = "snooze"
    private static let subjectKey = "subject"

    /// The buttons of the notifications. macOS wants them when the app starts.
    public static var categories: Set<UNNotificationCategory> {
        [
            UNNotificationCategory(
                identifier: category,
                actions: [
                    UNNotificationAction(identifier: openInBrowser, title: "Open in Browser"),
                    UNNotificationAction(identifier: snooze, title: "Remind Me in 1 Hour"),
                ],
                intentIdentifiers: []
            ),
            UNNotificationCategory(
                identifier: snoozeCategory,
                actions: [UNNotificationAction(identifier: snooze, title: "Remind Me in 1 Hour")],
                intentIdentifiers: []
            ),
        ]
    }

    private var center: UNUserNotificationCenter { .current() }

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func schedule(_ reminder: Reminder) async throws { try await center.add(Self.request(for: reminder)) }

    func cancel(_ ids: Set<Reminder.ID>) async {
        center.removePendingNotificationRequests(withIdentifiers: Array(ids))
        center.removeDeliveredNotifications(withIdentifiers: Array(ids))
    }

    func pending() async -> Set<Reminder.ID> {
        Set(await center.pendingNotificationRequests().map(\.identifier))
    }

    static func request(for reminder: Reminder, in calendar: Calendar = .current) throws -> UNNotificationRequest {
        let subject = reminder.subject
        let content = UNMutableNotificationContent()
        content.title = "Look at \(subject.name)"
        switch subject.kind {
        case .repository, .pullRequest:
            content.body = subject.title.map { oneLine($0) } ?? "\(subject.owner)/\(subject.repo)"
            content.categoryIdentifier = category
        case .jira:
            content.body = oneLine(subject.title ?? "")
            content.categoryIdentifier = category
        case .note:
            content.body = "A note in Tug"
            content.categoryIdentifier = snoozeCategory
        case .news(let item):
            content.body = item.source
            content.categoryIdentifier = snoozeCategory
        case .event(let event):
            content.title = oneLine(subject.name)
            content.body = reminder.text(of: event, in: .gregorian(like: calendar))
            content.categoryIdentifier = snoozeCategory
        }
        content.sound = .default
        content.userInfo = [subjectKey: try JSONEncoder().encode(subject)]

        return UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger(at: reminder.dueAt))
    }

    /// The moment in UTC, so that a reminder in 3 hours stays that when the Mac changes its time zone.
    static func trigger(at date: Date) -> UNCalendarNotificationTrigger {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var moment = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        moment.calendar = calendar
        moment.timeZone = .gmt
        return UNCalendarNotificationTrigger(dateMatching: moment, repeats: false)
    }

    public static func subject(of request: UNNotificationRequest) -> ReminderSubject? {
        (request.content.userInfo[subjectKey] as? Data).flatMap { try? JSONDecoder().decode(ReminderSubject.self, from: $0) }
    }
}
