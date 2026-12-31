import Shared
import SwiftUI

/// A PR in a widget: its title, and under it the repository with the number, and `details`. A click shows the PR, and a right-click has what it
/// has in the list of the window.
struct PRWidgetRow<Details: View>: View {
    @Environment(\.widgetWindow) private var window
    @Environment(\.openURL) private var openURL
    let pr: PullRequest
    let github: GitHubStore
    let comments: CommentsStore
    let others: OtherFeatures
    @ViewBuilder let details: Details

    var body: some View {
        WidgetRow(action: show) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    Text(pr.title)
                    Spacer(minLength: 0)
                    ReminderMark(reminders: others.reminders, id: pr.id)
                }
                HStack(spacing: 4) {
                    // A long name gives way in the middle, so that the number stays.
                    Text(ReminderSubject(pr).name).truncationMode(.middle).foregroundStyle(.secondary)
                    details
                }
                .font(.callout)
            }
            .lineLimit(1)
            .help(pr.title)
        }
        .contextMenu { PRMenuItems(pr: pr, comments: comments, others: others, openURL: openURL) }
    }

    private func show() {
        guard github.canShow(pr) else { return openURL(pr.url) }
        github.show(ReminderSubject(pr))
        window?.open()
    }
}
