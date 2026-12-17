import DashboardCore
import SwiftUI

@main
struct TugApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Tug", id: "dashboard") {
            ContentView()
                .environment(delegate.dashboard)
                .environment(delegate.reminders)
                .environment(delegate.actions)
                .environment(delegate.claude)
                .environment(delegate.runner)
                .environment(delegate.comments)
                .environment(delegate.notes)
                .environment(delegate.windows)
                .frame(minWidth: 940, minHeight: 480)
        }
        .defaultSize(width: 1180, height: 720)
        .commands {
            CommandGroup(before: .sidebar) {
                Button("Refresh") { Task { await delegate.dashboard.refresh() } }
                    .keyboardShortcut("r")
                Divider()
            }
            ReminderCommands(dashboard: delegate.dashboard, reminders: delegate.reminders)
            ActionCommands(dashboard: delegate.dashboard, actions: delegate.actions, runner: delegate.runner)
            NoteCommands(notes: delegate.notes, exporter: delegate.exporter)
        }

        Window("Actions", id: "actions") {
            ActionsWindow()
                .environment(delegate.actions)
                .environment(delegate.claude)
                .environment(delegate.windows)
                .frame(minWidth: 680, minHeight: 420)
        }
        .defaultSize(width: 860, height: 560)

        Window("Notes", id: "notes") {
            NotesWindow()
                .environment(delegate.notes)
                .environment(delegate.reminders)
                .environment(delegate.windows)
                .environment(delegate.exporter)
                .frame(minWidth: 640, minHeight: 400)
        }
        .defaultSize(width: 860, height: 560)
    }
}
