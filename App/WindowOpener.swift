import ActionsFeature
import CalendarFeature
import GitHubFeature
import JiraFeature
import NewsFeature
import NotesFeature
import RemindersFeature
import Shared
import SwiftUI

/// A window that shows the sheets and messages of what belongs to it.
enum AppWindow {
    case github, notes, news, jira, calendar

    /// What opens it.
    @MainActor var id: String {
        switch self {
        case .github: GitHubWindow.id
        case .notes: NotesWindow.id
        case .news: NewsWindow.id
        case .jira: JiraWindow.id
        case .calendar: CalendarWindow.id
        }
    }
}

extension ReminderSubject {
    /// Where the sheet and the messages of its reminders show. Only there, because the store has one of each at a time.
    var window: AppWindow {
        switch kind {
        case .repository, .pullRequest: .github
        case .note: .notes
        case .news: .news
        case .jira: .jira
        case .event: .calendar
        }
    }
}

extension Action.Kind {
    /// Where the messages about an action of this kind show.
    var window: AppWindow {
        switch self {
        case .repository, .branch, .comment: .github
        case .news: .news
        case .jira: .jira
        case .event: .calendar
        }
    }
}

extension View {
    /// The sheet and the messages of the reminders that belong to this window.
    func reminderDialogs(_ reminders: ReminderStore, for window: AppWindow) -> some View {
        reminderDialogs(reminders) { $0.window == window }
    }

    /// The install message and the failures of the actions that belong to this window.
    func actionDialogs(_ runner: ActionRunner, for window: AppWindow) -> some View {
        actionDialogs(runner) { $0.window == window }
    }
}

/// Opens windows from places without a SwiftUI environment, such as a click on a notification. Until a
/// window has appeared and given its `openWindow`, the requests wait.
@MainActor @Observable
final class WindowOpener {
    @ObservationIgnored private var openWindow: OpenWindowAction?
    @ObservationIgnored private var waiting: [String] = []

    func attach(_ openWindow: OpenWindowAction) {
        self.openWindow = openWindow
        let ids = waiting
        waiting = []
        for id in ids { openWindow(id: id) }
    }

    func open(_ id: String) {
        if let openWindow {
            openWindow(id: id)
        } else if !waiting.contains(id) {
            waiting.append(id)
        }
    }
}

extension View {
    /// Gives the window's `openWindow` to `WindowOpener`. Every window does, because macOS may reopen
    /// any one of them alone, such as only the Notes window after a restart.
    func attachesWindowOpener() -> some View {
        modifier(AttachesWindowOpener())
    }
}

private struct AttachesWindowOpener: ViewModifier {
    @Environment(WindowOpener.self) private var windows
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear { windows.attach(openWindow) }
    }
}
