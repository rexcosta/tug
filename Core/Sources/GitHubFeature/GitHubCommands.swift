import Shared
import SwiftUI

/// The GitHub menu of the menu bar.
public struct GitHubCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let reminders: any Reminding

    public init(reminders: any Reminding) { self.reminders = reminders }

    public var body: some Commands {
        CommandMenu("GitHub") {
            Button("Show GitHub") { openWindow(id: GitHubWindow.id) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Divider()
            SelectionItems(reminders: reminders)
        }
    }
}

/// The menu bar's way to what is otherwise in context menus.
struct SelectionItems: View {
    /// Only while the GitHub window is in front.
    @FocusedValue(GitHubStore.self) private var github
    let reminders: any Reminding

    var body: some View {
        SelectionMenu(title: "Remind Me About This PR", selection: github?.selectedPR) { pr in
            ReminderMenuItems(reminders: reminders, subject: ReminderSubject(pr))
        }
        SelectionMenu(title: "Remind Me About This Repository", selection: github?.selectedRepository) { repository in
            if let owner = github?.snapshot?.owner { ReminderMenuItems(reminders: reminders, subject: ReminderSubject(repository, owner: owner)) }
        }
    }
}

/// A submenu of the menu bar for what is selected in the GitHub window. macOS keeps a submenu on, whatever SwiftUI says, and it would open
/// empty. So without a selection, there is a plain item that is off.
struct SelectionMenu<Selection, Items: View>: View {
    let title: String
    let selection: Selection?
    @ViewBuilder let items: (Selection) -> Items

    var body: some View {
        if let selection { Menu(title) { items(selection) } } else { Button(title) {}.disabled(true) }
    }
}
