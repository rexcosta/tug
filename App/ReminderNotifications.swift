import AppKit
import CleanupFeature
import DashboardCore
import EmulatorsFeature
import FirebaseFeature
import NotesFeature
import UserNotifications

/// Shows reminders as macOS notifications, which also come while the app is closed.
struct NotificationScheduler: ReminderScheduler {
    static let category = "reminder"
    /// Without "Open in Browser": a note has nothing to open there, and for a news item a click does it. The
    /// value is older than news, and notifications that wait in macOS have it.
    static let snoozeCategory = "note-reminder"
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
        switch subject.kind {
        case .repository, .pullRequest:
            content.body = subject.title.map { oneLine($0) } ?? "\(subject.owner)/\(subject.repo)"
            content.categoryIdentifier = Self.category
        case .jira:
            content.body = oneLine(subject.title ?? "")
            content.categoryIdentifier = Self.category
        case .note:
            content.body = "A note in Tug"
            content.categoryIdentifier = Self.snoozeCategory
        case .news(let item):
            content.body = item.source
            content.categoryIdentifier = Self.snoozeCategory
        }
        content.sound = .default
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
    lazy var reminders = ReminderStore(scheduler: NotificationScheduler(), showWindow: { [windows] subject in
        if subject.window != .dashboard { windows.open(subject.window.rawValue) }
    })
    let actions = ActionStore()
    let claude = ClaudeStatus(locator: .live)
    let folders = FolderLinks()
    let comments = CommentsStore(client: .live)
    lazy var runner = ActionRunner(claude: claude, folders: folders, comments: comments, jira: jira)
    /// A deleted note takes its reminders with it.
    lazy var notes = NoteStore(folder: NoteStore.defaultFolder, onDelete: { [reminders] ids in
        Task { await reminders.removeAll(of: Set(ids.map(ReminderSubject.id(ofNote:)))) }
    }, showWindow: { [windows] in windows.open(NotesWindow.id) })
    let news = NewsStore(client: .live)
    let cleanup = CleanupStore()
    let firebase = FirebaseStore()
    let jira = JiraStore()
    let emulators = EmulatorStore()
    let windows = WindowOpener()
    let exporter = NoteExporter()

    /// A video ends with Tug, so it is saved first. macOS waits, also at logout. When one can't be saved in time, Tug stays and says why,
    /// and the next time it quits.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard emulators.holdsQuit else { return .terminateNow }
        Task {
            let areSaved = await emulators.finishRecordings()
            sender.reply(toApplicationShouldTerminate: areSaved)
            guard !areSaved else { return }
            windows.open(EmulatorsWindow.id)
            sender.activate()
        }
        return .terminateLater
    }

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
            UNNotificationCategory(
                identifier: NotificationScheduler.snoozeCategory,
                actions: [UNNotificationAction(identifier: NotificationScheduler.snooze, title: "Remind Me in 1 Hour")],
                intentIdentifiers: []
            ),
        ])
    }

    /// Here and not in a window, because Tug reads the news also while no window is open.
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await news.keepFresh() }
    }

    private func answer(_ action: String, _ id: Reminder.ID, _ subject: ReminderSubject?) async {
        switch action {
        case NotificationScheduler.snooze:
            await reminders.snooze(id)
        case NotificationScheduler.openInBrowser:
            if let url = subject?.url { NSWorkspace.shared.open(url) }
            if let item = subject?.jira { jira.markAsOpened(item) }
            await reminders.setRead(true, id)
        case UNNotificationDefaultActionIdentifier:
            if let subject { show(subject) }
            await reminders.setRead(true, id)
        default:
            break
        }
    }

    /// For a click on a reminder, in the panel or on its notification. A PR or a repository shows in the main window, a note and a work item
    /// in a window of their own, and the page of a news item in the browser.
    func show(_ subject: ReminderSubject) {
        switch subject.kind {
        case .repository, .pullRequest:
            dashboard.show(subject)
        case .note(let note):
            notes.reveal(note, name: subject.name)
            windows.open(NotesWindow.id)
        case .news(let item):
            if let page = subject.url { news.open(page, of: item.id) }
        case .jira:
            jira.show(subject)
            windows.open(AppWindow.jira.rawValue)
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
