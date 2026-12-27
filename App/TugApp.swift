import ActionsFeature
import CleanupFeature
import EmulatorsFeature
import FirebaseFeature
import GitHubFeature
import JiraFeature
import NewsFeature
import NotesFeature
import RemindersFeature
import SwiftUI

@main
struct TugApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Tug", id: DashboardStore.windowID) {
            DashboardWindow(
                store: delegate.dashboard, comments: delegate.comments, reminders: delegate.reminders, actions: delegate.runner
            ) {
                DashboardButtons(news: delegate.news, emulators: delegate.emulators, reminders: RemindersButton(
                    reminders: delegate.reminders, noteTitle: { delegate.notes.note($0)?.title }, show: delegate.show
                ))
            }
                .reminderDialogs(delegate.reminders, for: .dashboard)
                .actionDialogs(delegate.runner, for: .dashboard)
                // The reminders are in sync while this window is open.
                .task { await delegate.reminders.keepSynced() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    Task { await delegate.reminders.sync() }
                }
                .attachesWindowOpener()
                .environment(delegate.windows)
                .frame(minWidth: 940, minHeight: 480)
        }
        .defaultSize(width: 1180, height: 720)
        .commands {
            CommandGroup(before: .sidebar) {
                RefreshCommand(dashboard: delegate.dashboard)
                Divider()
            }
            ReminderCommands(dashboard: delegate.dashboard, reminders: delegate.reminders)
            ActionCommands(dashboard: delegate.dashboard, comments: delegate.comments, actions: delegate.runner)
            NoteCommands(notes: delegate.notes, exporter: delegate.exporter)
            NewsCommands(news: delegate.news, actions: delegate.runner)
            CleanupCommands()
            FirebaseCommands(firebase: delegate.firebase)
            JiraCommands(jira: delegate.jira, actions: delegate.runner)
            EmulatorCommands()
        }

        Window("Actions", id: ActionsWindow.id) {
            ActionsWindow(actions: delegate.actions, claude: delegate.claude)
                .attachesWindowOpener()
                .environment(delegate.windows)
                // The five kinds of actions need this width, or a name breaks.
                .frame(minWidth: 740, minHeight: 420)
        }
        .defaultSize(width: 860, height: 560)

        Window("Notes", id: NotesWindow.id) {
            NotesWindow(notes: delegate.notes, exporter: delegate.exporter, reminders: delegate.reminders)
                .reminderDialogs(delegate.reminders, for: .notes)
                .attachesWindowOpener()
                .environment(delegate.windows)
                .frame(minWidth: 640, minHeight: 400)
        }
        .defaultSize(width: 860, height: 560)

        Window("News", id: NewsWindow.id) {
            NewsWindow(news: delegate.news, reminders: delegate.reminders, notes: delegate.notes, actions: delegate.runner)
                .reminderDialogs(delegate.reminders, for: .news)
                .actionDialogs(delegate.runner, for: .news)
                .attachesWindowOpener()
                .environment(delegate.windows)
                .frame(minWidth: 640, minHeight: 400)
        }
        .defaultSize(width: 860, height: 560)

        Window("Cleanup", id: CleanupWindow.id) {
            CleanupWindow(cleanup: delegate.cleanup)
                .attachesWindowOpener()
                .environment(delegate.windows)
                .frame(minWidth: 640, minHeight: 400)
        }
        .defaultSize(width: 860, height: 560)

        Window("Firebase", id: FirebaseWindow.id) {
            FirebaseWindow(firebase: delegate.firebase)
                .attachesWindowOpener()
                .environment(delegate.windows)
                .frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 1040, height: 720)

        Window("Jira", id: JiraWindow.id) {
            JiraWindow(jira: delegate.jira, reminders: delegate.reminders, notes: delegate.notes, actions: delegate.runner)
                .reminderDialogs(delegate.reminders, for: .jira)
                .actionDialogs(delegate.runner, for: .jira)
                .attachesWindowOpener()
                .environment(delegate.windows)
                .frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 1040, height: 720)

        Window("Emulators", id: EmulatorsWindow.id) {
            EmulatorsWindow(emulators: delegate.emulators, notes: delegate.notes)
                .attachesWindowOpener()
                .environment(delegate.windows)
                .frame(minWidth: 720, minHeight: 440)
        }
        .defaultSize(width: 1040, height: 720)

        Settings {
            // So far, only Cleanup has any.
            TabView {
                CleanupSettings(cleanup: delegate.cleanup)
                    .tabItem { Label("Cleanup", systemImage: "internaldrive") }
            }
            .frame(width: 560, height: 600)
        }
    }
}
