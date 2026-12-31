import Shared
import SwiftUI

/// Runs an action on what the GitHub window has selected, for the Actions menu of the menu bar.
public struct GitHubActionItems: View {
    /// Only while that window is in front.
    @FocusedValue(GitHubStore.self) private var github
    let comments: CommentsStore
    let actions: any ActionRunning

    public init(comments: CommentsStore, actions: any ActionRunning) {
        self.comments = comments
        self.actions = actions
    }

    public var body: some View {
        SelectionMenu(title: "Run on This Repository", selection: github?.selectedRepository) { repository in
            if let owner = github?.snapshot?.owner {
                RunActionItems(target: .repository(owner: owner, name: repository.name, url: repository.url), actions: actions)
            }
        }
        SelectionMenu(title: "Run on This PR", selection: github?.selectedPR) { pr in
            RunActionItems(target: .branch(pr, comments: comments), actions: actions)
        }
    }
}
