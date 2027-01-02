import ActionsFeature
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
import StorageFeature
import SwiftUI

@main
struct TugApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Tug", id: DashboardStore.windowID) {
            FolderWindow(start: delegate.start) { features in
                DashboardWindow(dashboard: features.dashboard, openWindow: delegate.start.windows.open) {
                    DashboardButtons(news: features.news, emulators: features.emulators, reminders: RemindersButton(
                        reminders: features.reminders, noteTitle: { features.notes.note($0)?.title }, show: features.show
                    ))
                }
            }
            // The buttons of all features need this width, also when News and the alarm clock have a number. Otherwise macOS hides some in a menu.
            // 740 was measured for eleven buttons. The 60 points for each of the other two, Computer and Claude Sessions, are an estimate.
            .frame(minWidth: 860, minHeight: 400)
        }
        .defaultSize(width: 1180, height: 720)
        .commands {
            // None of these can do anything before the folder is open.
            if let features = delegate.start.features {
                CommandGroup(before: .sidebar) {
                    RefreshCommand(dashboard: features.dashboard)
                    Divider()
                }
                GitHubCommands(reminders: features.reminders)
                ActionCommands(comments: features.comments, actions: features.runner)
                NoteCommands(notes: features.notes, exporter: features.exporter)
                NewsCommands(news: features.news, actions: features.runner)
                CleanupCommands()
                FirebaseCommands(firebase: features.firebase)
                JiraCommands(jira: features.jira, actions: features.runner)
                CalendarCommands(calendar: features.calendar, actions: features.runner)
                EmulatorCommands()
                ComputerCommands()
                SessionCommands()
            }
        }

        Window("GitHub", id: GitHubWindow.id) {
            FolderWindow(start: delegate.start) { features in
                GitHubWindow(github: features.github, comments: features.comments, reminders: features.reminders, actions: features.runner)
                    .reminderDialogs(features.reminders, for: .github)
                    .actionDialogs(features.runner, for: .github)
            }
            .frame(minWidth: 940, minHeight: 480)
        }
        .defaultSize(width: 1180, height: 720)

        Window("Actions", id: ActionsWindow.id) {
            FolderWindow(start: delegate.start) { ActionsWindow(actions: $0.actions, claude: $0.claude) }
                // The six kinds of actions need this width, or a name breaks.
                .frame(minWidth: 800, minHeight: 420)
        }
        .defaultSize(width: 860, height: 560)

        Window("Notes", id: NotesWindow.id) {
            FolderWindow(start: delegate.start) { features in
                NotesWindow(notes: features.notes, exporter: features.exporter, reminders: features.reminders)
                    .reminderDialogs(features.reminders, for: .notes)
            }
            .frame(minWidth: 640, minHeight: 400)
        }
        .defaultSize(width: 860, height: 560)

        Window("News", id: NewsWindow.id) {
            FolderWindow(start: delegate.start) { features in
                NewsWindow(news: features.news, reminders: features.reminders, notes: features.notes, actions: features.runner)
                    .reminderDialogs(features.reminders, for: .news)
                    .actionDialogs(features.runner, for: .news)
            }
            .frame(minWidth: 640, minHeight: 400)
        }
        .defaultSize(width: 860, height: 560)

        Window("Cleanup", id: CleanupWindow.id) {
            FolderWindow(start: delegate.start) { CleanupWindow(cleanup: $0.cleanup) }
                .frame(minWidth: 640, minHeight: 400)
        }
        .defaultSize(width: 860, height: 560)

        Window("Firebase", id: FirebaseWindow.id) {
            FolderWindow(start: delegate.start) { FirebaseWindow(firebase: $0.firebase) }
                .frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 1040, height: 720)

        Window("Jira", id: JiraWindow.id) {
            FolderWindow(start: delegate.start) { features in
                JiraWindow(jira: features.jira, reminders: features.reminders, notes: features.notes, actions: features.runner)
                    .reminderDialogs(features.reminders, for: .jira)
                    .actionDialogs(features.runner, for: .jira)
            }
            .frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 1040, height: 720)

        Window("Calendar", id: CalendarWindow.id) {
            FolderWindow(start: delegate.start) { features in
                CalendarWindow(
                    calendar: features.calendar, reminders: features.reminders, actions: features.runner,
                    noteTitle: { features.notes.note($0)?.title }, show: features.show
                )
                    .reminderDialogs(features.reminders, for: .calendar)
                    .actionDialogs(features.runner, for: .calendar)
            }
            .frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 1040, height: 720)

        Window("Emulators", id: EmulatorsWindow.id) {
            FolderWindow(start: delegate.start) { EmulatorsWindow(emulators: $0.emulators, notes: $0.notes) }
                .frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 1040, height: 720)

        Window("Computer", id: ComputerWindow.id) {
            FolderWindow(start: delegate.start) { ComputerWindow(computer: $0.computer) }
                .frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 1040, height: 720)

        Window("Claude Sessions", id: SessionsWindow.id) {
            FolderWindow(start: delegate.start) { SessionsWindow(sessions: $0.sessions) }
                .frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 1040, height: 720)

        Settings {
            FolderWindow(start: delegate.start) { features in
                TabView {
                    CleanupSettings(cleanup: features.cleanup)
                        .tabItem { Label("Cleanup", systemImage: "internaldrive") }
                    DataSettings(
                        folder: delegate.start.folder, storage: features.storage, noteTitle: NoteStore.title(ofSaved:),
                        showNotes: { features.notes.show(broughtBack: $0) }, quit: { delegate.quit() }
                    )
                        .tabItem { Label("Data", systemImage: "folder") }
                }
            }
            .frame(width: 560, height: 600)
        }
    }
}
