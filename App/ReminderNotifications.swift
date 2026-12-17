import AppKit
import DashboardCore
import UserNotifications

/// Shows reminders as macOS notifications, which also come while the app is closed.
struct NotificationScheduler: ReminderScheduler {
    static let category = "reminder"
    static let openInBrowser = "open-in-browser"
    static let snooze = "snooze"
    private static let subjectKey = "subject"

    private var center: UNUserNotificationCenter { .current() }

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func schedule(_ reminder: Reminder) async throws {
        let subject = reminder.subject
        let content = UNMutableNotificationContent()
        content.title = "Look at \(subject.name)"
        content.body = subject.title.map { oneLine($0) } ?? "\(subject.owner)/\(subject.repo)"
        content.sound = .default
        content.categoryIdentifier = Self.category
        content.userInfo = [Self.subjectKey: try JSONEncoder().encode(subject)]

        try await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: Self.trigger(at: reminder.dueAt)))
    }

    func cancel(_ ids: Set<Reminder.ID>) async {
        center.removePendingNotificationRequests(withIdentifiers: Array(ids))
        center.removeDeliveredNotifications(withIdentifiers: Array(ids))
    }

    func pending() async -> Set<Reminder.ID> {
        Set(await center.pendingNotificationRequests().map(\.identifier))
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

    static func subject(of request: UNNotificationRequest) -> ReminderSubject? {
        (request.content.userInfo[subjectKey] as? Data).flatMap { try? JSONDecoder().decode(ReminderSubject.self, from: $0) }
    }
}

/// Owns the state of the app, because a click on a notification can arrive before there is a window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let dashboard = DashboardStore(client: .live)
    let reminders = ReminderStore(scheduler: NotificationScheduler())
    let actions = ActionStore()
    let claude = ClaudeStatus(locator: .live)
    let folders = FolderLinks()
    let comments = CommentsStore(client: .live)
    lazy var runner = ActionRunner(claude: claude, folders: folders, comments: comments)
    let notes = NoteStore(folder: NoteStore.defaultFolder)
    let windows = WindowOpener()

    /// What was typed in the last second of a note.
    func applicationWillTerminate(_ notification: Notification) {
        notes.flush()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The files of runs that Terminal never started, as after a crash.
        TerminalScript.removeOld(in: TerminalScript.parent, before: .now.addingTimeInterval(-3600))
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: NotificationScheduler.category,
                actions: [
                    UNNotificationAction(identifier: NotificationScheduler.openInBrowser, title: "Open in Browser"),
                    UNNotificationAction(identifier: NotificationScheduler.snooze, title: "Remind Me in 1 Hour"),
                ],
                intentIdentifiers: []
            ),
        ])
    }

    private func answer(_ action: String, _ id: Reminder.ID, _ subject: ReminderSubject?) async {
        switch action {
        case NotificationScheduler.snooze:
            await reminders.snooze(id)
        case NotificationScheduler.openInBrowser:
            if let url = subject?.url { NSWorkspace.shared.open(url) }
            await reminders.setRead(true, id)
        case UNNotificationDefaultActionIdentifier:
            if let subject { dashboard.show(subject) }
            await reminders.setRead(true, id)
        default:
            break
        }
    }

    // A notification would not show while the app is in front.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        let id = response.notification.request.identifier
        let subject = NotificationScheduler.subject(of: response.notification.request)
        nonisolated(unsafe) let finish = completionHandler

        Task { @MainActor in
            await answer(action, id, subject)
            finish()
        }
    }
}
