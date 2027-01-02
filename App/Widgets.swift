import CalendarFeature
import CleanupFeature
import ComputerFeature
import EmulatorsFeature
import GitHubFeature
import NewsFeature
import NotesFeature
import RemindersFeature
import SessionsFeature
import Shared

extension Features {
    /// The widgets of the dashboard, in the order in which they show. A new one needs only its type in the folder of its feature, and a line here.
    var widgets: [any DashboardWidget] {
        [
            // First, because a session that waits does nothing until the person answers.
            SessionsWidget(sessions: sessions),
            WaitingForReviewWidget(github: github, comments: comments, reminders: reminders, actions: runner),
            MyPullRequestsWidget(github: github, comments: comments, reminders: reminders, actions: runner),
            // `self` is weak, because it holds the dashboard, and that holds this.
            TodaysRemindersWidget(reminders: reminders, noteTitle: { [notes] in notes.note($0)?.title }, show: { [weak self] in self?.show($0) }),
            NextEventsWidget(calendar: calendar, reminders: reminders, actions: runner),
            QuickNoteWidget(notes: notes, reminders: reminders),
            UnreadNewsWidget(news: news),
            DevicesWidget(emulators: emulators),
            DiskSpaceWidget(cleanup: cleanup),
            ComputerWidget(computer: computer),
        ]
    }
}
