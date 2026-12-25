import DashboardCore
import SwiftUI

/// The Jira menu of the menu bar.
struct JiraCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let jira: JiraStore

    var body: some Commands {
        CommandMenu("Jira") {
            Button("Show Jira") { openWindow(id: "jira") }
                .keyboardShortcut("j", modifiers: [.command, .shift])
            Button("Mark All as Read") { jira.markAllAsRead() }
                .disabled(jira.newCount == 0)
        }
    }
}
