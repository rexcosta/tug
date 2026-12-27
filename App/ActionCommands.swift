import ActionsFeature
import GitHubFeature
import Shared
import SwiftUI

/// The Actions menu of the menu bar.
struct ActionCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let dashboard: DashboardStore
    let comments: CommentsStore
    let actions: any ActionRunning

    var body: some Commands {
        CommandMenu("Actions") {
            Button("Show Actions") { openWindow(id: ActionsWindow.id) }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            Divider()
            DashboardActionItems(dashboard: dashboard, comments: comments, actions: actions)
        }
    }
}
