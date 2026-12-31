import Shared
import SwiftUI

/// "What do my PRs need from me?" The open PRs of the person in all of GitHub, each with what it needs, or what it waits for.
public struct MyPullRequestsWidget: DashboardWidget {
    let github: GitHubStore
    let comments: CommentsStore
    let others: OtherFeatures

    public init(github: GitHubStore, comments: CommentsStore, reminders: any Reminding, actions: any ActionRunning) {
        self.github = github
        self.comments = comments
        others = OtherFeatures(reminders: reminders, actions: actions)
    }

    public var id: String { "github.mine" }
    public var title: String { "My Pull Requests" }
    public var symbol: String { "arrow.triangle.pull" }
    public var windowID: String? { GitHubWindow.id }

    public var state: WidgetState { github.search.state(of: \.mine, orEmpty: "You have no open pull requests.") }
    public var problem: String? { github.search.problem }
    public var readAt: Date? { github.search.found?.fetchedAt }

    public var content: some View { WidgetRows(github.search.found?.mine ?? [], row: row) }

    func row(of found: FoundPR) -> some View {
        PRWidgetRow(pr: found.pr, github: github, comments: comments, others: others) {
            if let status = found.status { PRStatusLabel(status: status).fixedSize().padding(.leading, 4) }
        }
    }

    public var refreshInterval: Duration? { .seconds(300) }
    public func refresh() async { await github.search.refresh() }
    /// The window may be open already, with what it read before the login was gone.
    public func setUp() { Task { await github.refresh() } }
}

/// In the words, symbols and colors of the window, where it has them.
private struct PRStatusLabel: View {
    let status: PRStatus

    var body: some View {
        switch status {
        case .draft: StatusLabel(status: .draft)
        case .conflicts: Label("Has conflicts", systemImage: "arrow.triangle.branch").foregroundStyle(.red)
        case .checksFailed: checks("Checks failed", .failure)
        case .changesRequested: StatusLabel(status: .changesRequested)
        case .readyToMerge: Label("Ready to merge", systemImage: "arrow.triangle.merge").foregroundStyle(.green)
        case .checksRunning: checks("Checks running", .pending)
        case .reviewRequired: StatusLabel(status: .reviewRequired)
        case .approved: StatusLabel(status: .approved)
        }
    }

    private func checks(_ words: String, _ result: Check.Result) -> some View {
        Label(words, systemImage: result.symbol).foregroundStyle(result.color)
    }
}
