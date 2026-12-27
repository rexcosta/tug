import DashboardCore
import SwiftUI

/// The Actions menu of the menu bar.
struct ActionCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let dashboard: DashboardStore
    let comments: CommentsStore
    let actions: ActionStore
    let runner: ActionRunner

    var body: some Commands {
        CommandMenu("Actions") {
            Button("Show Actions") { openWindow(id: "actions") }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            Divider()
            Menu("Run on This Repository") {
                if let repository = dashboard.selectedRepository, let owner = dashboard.snapshot?.owner {
                    RunActionItems(
                        target: .repository(owner: owner, name: repository.name, url: repository.url), actions: actions, runner: runner
                    )
                }
            }
            .disabled(dashboard.selectedRepository == nil)
            Menu("Run on This PR") {
                if let pr = dashboard.selectedPR {
                    RunActionItems(target: .branch(pr, comments: comments), actions: actions, runner: runner)
                }
            }
            .disabled(dashboard.selectedPR == nil)
        }
    }
}
