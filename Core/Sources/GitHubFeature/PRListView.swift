import Shared
import SwiftUI

struct PRListView: View {
    @Environment(GitHubStore.self) private var store
    let others: OtherFeatures

    var body: some View {
        @Bindable var store = store

        if let repository = store.selectedRepository, let snapshot = store.snapshot {
            let groups = repository.groupedPRs(viewer: snapshot.viewer)

            List(selection: $store.selectedPRID) {
                if !groups.mine.isEmpty {
                    Section("With you") { rows(groups.mine, snapshot) }
                }
                if !groups.others.isEmpty {
                    Section(groups.mine.isEmpty ? "Open PRs" : "Other open PRs") { rows(groups.others, snapshot) }
                }
                if repository.hasUnreadPRs {
                    Text("Showing the \(repository.prs.count) most recently updated of \(repository.openPRCount) open PRs.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .selectionDisabled()
                }
            }
            .overlay {
                if repository.prs.isEmpty {
                    if let error = repository.loadError {
                        ContentUnavailableView("Can’t read the PRs", systemImage: "exclamationmark.triangle", description: Text(error))
                    } else {
                        ContentUnavailableView("No open PRs", systemImage: "checkmark.circle")
                    }
                }
            }
        } else {
            ContentUnavailableView("No repository selected", systemImage: "folder")
        }
    }

    private func rows(_ prs: [PullRequest], _ snapshot: Snapshot) -> some View {
        ForEach(prs) { PRRow(pr: $0, role: $0.role(of: snapshot.viewer), now: snapshot.fetchedAt, others: others) }
    }
}

private struct PRRow: View {
    @Environment(\.openURL) private var openURL
    @Environment(CommentsStore.self) private var comments
    let pr: PullRequest
    let role: Role?
    let now: Date
    let others: OtherFeatures

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(oneLine(pr.title))
                    .fontWeight(.medium)
                    .lineLimit(2)
                Spacer(minLength: 4)
                ReminderMark(reminders: others.reminders, id: pr.id)
                if let role { RoleTag(role: role) }
            }
            HStack(spacing: 8) {
                StatusLabel(status: pr.reviewStatus)
                ChecksSummary(pr: pr)
            }
            .font(.callout)
            Text("#\(String(pr.number)) by \(pr.author.login), \(ago(pr.lastChangeAt, now: now))")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
        .contextMenu { PRMenuItems(pr: pr, comments: comments, others: others, openURL: openURL) }
    }
}

/// For a right-click on a PR, here and in the widgets of the dashboard. The stores go in as values, as in every other menu of the app.
struct PRMenuItems: View {
    let pr: PullRequest
    let comments: CommentsStore
    let others: OtherFeatures
    let openURL: OpenURLAction

    var body: some View {
        Button("Open in Browser") { openURL(pr.url) }
        RemindMenu(reminders: others.reminders, subject: ReminderSubject(pr))
        Menu("Run Action") { RunActionItems(target: .branch(pr, comments: comments), actions: others.actions) }
    }
}

struct RoleTag: View {
    @Environment(\.backgroundProminence) private var prominence
    let role: Role

    var body: some View {
        Text(role == .author ? "Author" : "Reviewer")
            .font(.caption.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .rowColor(.tint)
            .background(prominence == .increased ? AnyShapeStyle(.white.opacity(0.2)) : AnyShapeStyle(.tint.opacity(0.15)), in: .capsule)
    }
}

struct StatusLabel: View {
    let status: ReviewStatus

    var body: some View {
        switch status {
        case .draft: Label("Draft", systemImage: "pencil.circle").rowColor(.secondary)
        case .approved: Label("Approved", systemImage: "checkmark.circle.fill").rowColor(.green)
        case .changesRequested: Label("Changes requested", systemImage: "xmark.circle.fill").rowColor(.red)
        case .reviewRequired: Label("Review required", systemImage: "eye.circle").rowColor(.orange)
        }
    }
}

struct ChecksSummary: View {
    let pr: PullRequest

    var body: some View {
        if pr.checks.isEmpty {
            Text("No checks").foregroundStyle(.secondary)
        } else {
            HStack(spacing: 8) {
                ForEach([Check.Result.success, .failure, .pending], id: \.self) { result in
                    let count = pr.checks(result).count
                    if count > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: result.symbol).imageScale(.small)
                            Text(count, format: .number).monospacedDigit()
                        }
                        .rowColor(result.color)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(count) checks \(result.word)")
                    }
                }
            }
        }
    }
}

extension Check.Result {
    var symbol: String {
        switch self {
        case .success: "checkmark"
        case .failure: "xmark"
        case .pending: "circle.dotted"
        }
    }

    var color: Color {
        switch self {
        case .success: .green
        case .failure: .red
        case .pending: .orange
        }
    }

    var word: String {
        switch self {
        case .success: "passed"
        case .failure: "failed"
        case .pending: "pending"
        }
    }
}
