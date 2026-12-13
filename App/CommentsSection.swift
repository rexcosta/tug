import AppKit
import DashboardCore
import SwiftUI

/// All comments of the PR, oldest first, read from GitHub when the details show and again when
/// the PR changes. An action can run on each of them.
struct CommentsSection: View {
    @Environment(CommentsStore.self) private var comments
    let pr: PullRequest
    let now: Date

    var body: some View {
        let state = comments.state(of: pr)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Comments").font(.headline)
                if case .loaded(let list) = state, !list.isEmpty {
                    Text(list.count, format: .number).foregroundStyle(.secondary)
                }
            }
            switch state {
            case .loading:
                ProgressView().controlSize(.small)
            case .failed(let reason):
                Label("Can’t read the comments: \(reason)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Button("Try Again") { Task { await comments.reload(pr) } }
            case .loaded(let list) where list.isEmpty:
                Text("No comments").foregroundStyle(.secondary)
            case .loaded(let list):
                ForEach(list) { CommentRow(comment: $0, pr: pr, now: now) }
            }
        }
        .task(id: pr.lastChangeAt) { await comments.load(pr) }
    }
}

private struct CommentRow: View {
    private static let shortLines = 12

    let comment: PRComment
    let pr: PullRequest
    let now: Date
    @State private var isExpanded = false

    private var text: String { comment.body.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isLong: Bool {
        text.count > 1000 || text.split(separator: "\n", omittingEmptySubsequences: false).count > Self.shortLines
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Text(text)
                .lineLimit(isExpanded ? nil : Self.shortLines)
                .textSelection(.enabled)
            if isLong {
                Button(isExpanded ? "Show Less" : "Show More") { isExpanded.toggle() }
                    .buttonStyle(.link)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        .contextMenu { CommentMenuItems(comment: comment, pr: pr) }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(comment.author.login).fontWeight(.semibold)
            if comment.author.isBot { CommentTag(text: "bot") }
            Text(ago(comment.createdAt, now: now)).foregroundStyle(.secondary)
            if let place {
                Text(place).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            if case .code(_, _, let isResolved, let isOutdated) = comment.kind {
                if isResolved { CommentTag(text: "Resolved") }
                if isOutdated { CommentTag(text: "Outdated") }
            }
            Spacer(minLength: 4)
            // Right-clicking selectable text can show the text's own menu instead of this one.
            Menu { CommentMenuItems(comment: comment, pr: pr) } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Run an action on this comment, open it or copy its link")
            .accessibilityLabel("Comment by \(comment.author.login)")
        }
        .font(.callout)
    }

    /// What kind of review it is, or where on the code it is.
    private var place: String? {
        switch comment.kind {
        case .conversation: nil
        case .review(let state): state.title
        case .code(let file, let line, _, _): line.map { "\(file), line \($0)" } ?? file
        }
    }
}

private struct CommentMenuItems: View {
    @Environment(\.openURL) private var openURL
    @Environment(ActionStore.self) private var actions
    @Environment(ActionRunner.self) private var runner
    let comment: PRComment
    let pr: PullRequest

    var body: some View {
        Menu("Run Action") { RunActionItems(target: .comment(comment, on: pr), actions: actions, runner: runner) }
        Button("Open in Browser") { openURL(comment.url) }
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(comment.url.absoluteString, forType: .string)
        }
    }
}

private struct CommentTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.quaternary, in: .capsule)
    }
}

extension Review.State {
    fileprivate var title: String {
        switch self {
        case .approved: "Approved"
        case .changesRequested: "Changes requested"
        case .commented: "Commented"
        case .dismissed: "Dismissed"
        case .pending: "Pending"
        }
    }
}
