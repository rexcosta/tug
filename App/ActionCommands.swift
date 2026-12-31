import ActionsFeature
import GitHubFeature
import Shared
import SwiftUI

/// The Actions menu of the menu bar.
struct ActionCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let comments: CommentsStore
    let actions: any ActionRunning

    var body: some Commands {
        CommandMenu("Actions") {
            Button("Show Actions") { openWindow(id: ActionsWindow.id) }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            Divider()
            GitHubActionItems(comments: comments, actions: actions)
        }
    }
}
