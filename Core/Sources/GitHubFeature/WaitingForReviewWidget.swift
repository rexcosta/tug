import Shared
import SwiftUI

/// "Who is waiting for me?" The open PRs in all of GitHub that wait for a review of the person, or of one of their teams.
public struct WaitingForReviewWidget: DashboardWidget {
    let github: GitHubStore
    let comments: CommentsStore
    let others: OtherFeatures

    public init(github: GitHubStore, comments: CommentsStore, reminders: any Reminding, actions: any ActionRunning) {
        self.github = github
        self.comments = comments
        others = OtherFeatures(reminders: reminders, actions: actions)
    }

    public var id: String { "github.waiting" }
    public var title: String { "Waiting for My Review" }
    public var symbol: String { "eye" }
    public var windowID: String? { GitHubWindow.id }

    public var state: WidgetState { github.search.state(of: \.waiting, orEmpty: "Nobody waits for your review.") }
    public var problem: String? { github.search.problem }
    public var readAt: Date? { github.search.found?.fetchedAt }

    public var content: some View {
        // "3 days ago" stays right while the dashboard is open.
        TimelineView(.everyMinute) { time in
            WidgetRows(github.search.found?.waiting ?? []) { row(of: $0, now: time.date) }
        }
    }

    func row(of found: FoundPR, now: Date) -> some View {
        PRWidgetRow(pr: found.pr, github: github, comments: comments, others: others) {
            Group {
                Text("· \(found.pr.author.login)")
                // The names give way, and not the time.
                Text("· \(ago(found.waitingSince, now: now))").fixedSize()
            }
            .foregroundStyle(.secondary)
        }
    }

    public var refreshInterval: Duration? { .seconds(300) }
    public func refresh() async { await github.search.refresh() }
    /// The window may be open already, with what it read before the login was gone.
    public func setUp() { Task { await github.refresh() } }
}
