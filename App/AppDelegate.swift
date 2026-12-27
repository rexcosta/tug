import AppKit
import CleanupFeature
import DashboardCore
import EmulatorsFeature
import FirebaseFeature
import NotesFeature
import RemindersFeature
import UserNotifications

/// Owns the state of the app, because a click on a notification can arrive before there is a window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let dashboard = DashboardStore(client: .live)
    lazy var reminders = ReminderStore { [windows] subject in
        if subject.window != .dashboard { windows.open(subject.window.rawValue) }
    }
    let actions = ActionStore()
    let claude = ClaudeStatus(locator: .live)
    let folders = FolderLinks()
    let comments = CommentsStore(client: .live)
    lazy var runner = ActionRunner(actions: actions, claude: claude, folders: folders, showWindow: { [windows] in windows.open("actions") })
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
        center.setNotificationCategories(NotificationScheduler.categories)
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
