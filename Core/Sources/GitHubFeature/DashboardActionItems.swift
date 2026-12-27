import Shared
import SwiftUI

/// Runs an action on what the main window has selected, for the Actions menu of the menu bar.
public struct DashboardActionItems: View {
    let dashboard: DashboardStore
    let comments: CommentsStore
    let actions: any ActionRunning

    public init(dashboard: DashboardStore, comments: CommentsStore, actions: any ActionRunning) {
        self.dashboard = dashboard
        self.comments = comments
        self.actions = actions
    }

    public var body: some View {
        Menu("Run on This Repository") {
            if let repository = dashboard.selectedRepository, let owner = dashboard.snapshot?.owner {
                RunActionItems(target: .repository(owner: owner, name: repository.name, url: repository.url), actions: actions)
            }
        }
        .disabled(dashboard.selectedRepository == nil)
        Menu("Run on This PR") {
            if let pr = dashboard.selectedPR {
                RunActionItems(target: .branch(pr, comments: comments), actions: actions)
            }
        }
        .disabled(dashboard.selectedPR == nil)
    }
}
