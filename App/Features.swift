import ActionsFeature
import AppKit
import CalendarFeature
import CleanupFeature
import ComputerFeature
import DashboardFeature
import EmulatorsFeature
import FirebaseFeature
import GitHubFeature
import JiraFeature
import NewsFeature
import NotesFeature
import RemindersFeature
import SessionsFeature
import Shared
import StorageFeature
import UserNotifications

/// The stores of all features, and what connects them.
@MainActor
final class Features {
    let storage: FolderStorage
    private let windows: WindowOpener
    let github: GitHubStore
    let reminders: ReminderStore
    let actions: ActionStore
    let claude = ClaudeStatus()
    let sessions: SessionStore
    let comments = CommentsStore()
    let runner: ActionRunner
    let notes: NoteStore
    let news: NewsStore
    let cleanup = CleanupStore()
    let firebase: FirebaseStore
    let jira: JiraStore
    let calendar: CalendarStore
    let emulators = EmulatorStore()
    let computer = ComputerStore()
    let exporter = NoteExporter()
    /// The main window. Last, because its widgets need the stores.
    private(set) lazy var dashboard = DashboardStore(widgets: widgets)

    init(storage: FolderStorage, windows: WindowOpener) {
        self.storage = storage
        self.windows = windows
        storage.windowForQuestions = NotesWindow.id
        github = GitHubStore(storage: storage)
        news = NewsStore(storage: storage)
        firebase = FirebaseStore(storage: storage)
        jira = JiraStore(storage: storage)
        calendar = CalendarStore(storage: storage)
        sessions = SessionStore(claude: claude)
        let reminders = ReminderStore(storage: storage) { windows.open($0.window.id) }
        self.reminders = reminders
        actions = ActionStore(storage: storage)
        runner = ActionRunner(
            actions: actions, claude: claude, storage: storage, showWindow: { windows.open(ActionsWindow.id) },
            showMessage: { windows.open($0.window.id) }
        )
        // A deleted note takes its reminders with it, and one with another title gives it to them.
        notes = NoteStore(storage: storage, onDelete: { ids in
            Task { await reminders.removeAll(of: Set(ids.map(ReminderSubject.id(ofNote:)))) }
        }, onSave: { note in
            Task { await reminders.rename { $0 == note.id ? note.title : nil } }
        }, showWindow: { windows.open(NotesWindow.id) })
    }

    /// What Tug follows also while no window is open. Until the task is cancelled.
    func follow() async {
        async let news: Void = news.keepFresh()
        async let synced: Void = reminders.keepSynced { [notes] in notes.note($0)?.title }
        async let calendar: Void = calendar.follow(reminders)
        // In another time zone, a reminder for 9:00 comes at another moment.
        for await _ in NotificationCenter.default.notifications(named: .NSSystemTimeZoneDidChange).map({ _ in () }) { await reminders.sync() }
        _ = await (news, synced, calendar)
    }

    /// For a click on a button of a notification, or on the notification itself.
    func answer(_ action: String, _ id: Reminder.ID, _ subject: ReminderSubject?) async {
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

    /// For a click on a reminder, in the panel, on the dashboard or on its notification. The page of a news item shows in the browser, and
    /// everything else in the window of its feature.
    func show(_ subject: ReminderSubject) {
        switch subject.kind {
        case .repository, .pullRequest:
            github.show(subject)
            windows.open(GitHubWindow.id)
        case .note(let note):
            notes.reveal(note, name: subject.name)
            windows.open(NotesWindow.id)
        case .news(let item):
            if let page = subject.url { news.open(page, of: item) }
        case .jira:
            jira.show(subject)
            windows.open(JiraWindow.id)
        case .event:
            calendar.show(subject)
            windows.open(CalendarWindow.id)
        }
    }

    // MARK: Quitting

    /// Saves what would be lost. False when Tug has to stay.
    func finish() async -> Bool {
        // A video ends with Tug. When one can't be saved in time, Tug stays and says why, and the next time it quits.
        if emulators.holdsQuit, await !emulators.finishRecordings() {
            windows.open(EmulatorsWindow.id)
            NSApp.activate()
            return false
        }
        let wasLeft = notes.isLeft
        guard await save() else {
            // The Notes window is still open.
            if !wasLeft { notes.enter() }
            return false
        }
        await storage.makeLastVersion()
        // The person can type while git works, and that waits for git.
        guard !notes.hasUnsaved, !storage.isSaving else {
            let canQuit = await save()
            if !canQuit, !wasLeft { notes.enter() }
            return canQuit
        }
        return true
    }

    /// False when something can't be saved, and the person wants to stay.
    private func save() async -> Bool {
        var problem: String?
        // The person can still type while the disk is busy.
        repeat {
            // What is in its field on the dashboard has no file yet.
            notes.saveQuickNote()
            notes.leave()
            problem = await storage.finish()
        } while notes.hasUnsaved
        return problem.map(askToQuit) ?? true
    }

    private func askToQuit(_ problem: String) -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Tug can’t save your data"
        alert.informativeText = "\(problem)\n\nIf you quit now, what isn’t saved is lost."
        alert.addButton(withTitle: "Don’t Quit")
        alert.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }
}
