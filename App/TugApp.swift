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
            ActionCommands(actions: delegate.actions)
        }

        Window("Actions", id: "actions") {
            ActionsWindow()
                .environment(delegate.actions)
                .environment(delegate.claude)
                .frame(minWidth: 680, minHeight: 420)
        }
        .defaultSize(width: 860, height: 560)
    }
}
