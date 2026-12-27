import Shared
import SwiftUI

/// The Jira menu of the menu bar.
public struct JiraCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let jira: JiraStore
    let actions: any ActionRunning

    public init(jira: JiraStore, actions: any ActionRunning) {
        self.jira = jira
        self.actions = actions
    }

    public var body: some Commands {
        CommandMenu("Jira") {
            Button("Show Jira") { openWindow(id: JiraWindow.id) }
                .keyboardShortcut("j", modifiers: [.command, .shift])
            Button("Mark All as Read") { jira.markAllAsRead() }
                .disabled(jira.newCount == 0)
            Divider()
            // Of the project of the selected work item.
            Button("Choose Folder for Actions…") {
                guard let item = jira.page?.item else { return }
                Task { await actions.chooseFolder(for: ActionFolder(item)) }
            }
            .disabled(jira.page?.item == nil)
        }
    }
}
