import DashboardCore
import SwiftUI

struct PRDetailView: View {
    @Environment(\.openURL) private var openURL
    @Environment(ReminderStore.self) private var reminders
    @Environment(ActionStore.self) private var actionStore
    @Environment(ActionRunner.self) private var runner
    let pr: PullRequest
    let viewer: String
    let now: Date

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                actions
                checks
                lastMessage
            }
            .padding(24)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(Text(pr.title).bold()) \(Text("#\(String(pr.number))").foregroundStyle(.secondary))")
                .font(.title2)
                .textSelection(.enabled)
            HStack(spacing: 10) {
                StatusLabel(status: pr.reviewStatus)
                if let role = pr.role(of: viewer) { RoleTag(role: role) }
            }
            Text("By \(pr.author.login), updated \(ago(pr.lastChangeAt, now: now))")
                .foregroundStyle(.secondary)
            Label(pr.commentCount == 1 ? "1 comment" : "\(pr.commentCount) comments", systemImage: "bubble.left")
                .foregroundStyle(.secondary)
                .help("Comments from people. Bots are not counted.")
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button { openURL(pr.url) } label: {
                    Label("Open in Browser", systemImage: "arrow.up.right")
                }
                .keyboardShortcut("o")
                RemindMenu(reminders: reminders, subject: ReminderSubject(pr)).fixedSize()
                Menu {
                    RunActionItems(target: .branch(pr), actions: actionStore, runner: runner)
                } label: {
                    Label("Run Action", systemImage: "terminal")
                }
                .fixedSize()
                PingButton(pr: pr, viewer: viewer, now: now)
            }
            .controlSize(.large)
            if let status = reminderStatus(of: pr.id, in: reminders) {
                HStack(spacing: 6) {
                    ReminderMark(id: pr.id)
                    Text(status).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(status)
            }
            PingError(pr: pr)
        }
    }

    private var checks: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Checks").font(.headline)
            if pr.checks.isEmpty {
                Text("No checks").foregroundStyle(.secondary)
            }
            ForEach([Check.Result.failure, .pending], id: \.self) { result in
                ForEach(Array(pr.checks(result).enumerated()), id: \.offset) { _, check in
                    Label(check.name, systemImage: result.symbol).foregroundStyle(result.color)
                }
            }
            let passed = pr.checks(.success)
            if !passed.isEmpty {
                DisclosureGroup {
                    Text(passed.map(\.name).joined(separator: ", "))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                } label: {
                    Label("\(passed.count) passed", systemImage: Check.Result.success.symbol)
                        .foregroundStyle(Check.Result.success.color)
                }
            }
        }
    }

    @ViewBuilder private var lastMessage: some View {
        if let message = pr.lastMessage {
            VStack(alignment: .leading, spacing: 8) {
                Text("Last message").font(.headline)
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(Text(message.author.login).fontWeight(.semibold)), \(ago(message.createdAt, now: now))")
                    Text(message.body.trimmingCharacters(in: .whitespacesAndNewlines))
                        .lineLimit(12)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
            }
        }
    }
}

/// Posts a comment everyone who can see the PR can read, so it shows the text and asks first.
private struct PingButton: View {
    @Environment(DashboardStore.self) private var store
    let pr: PullRequest
    let viewer: String
    let now: Date
    @State private var isAsking = false

    var body: some View {
        switch store.pingState(of: pr) {
        case .unavailable:
            EmptyView()
        case .available:
            Button { isAsking = true } label: {
                Label("Ping Reviewers…", systemImage: "bell")
            }
            .help("No activity for more than 48 hours")
            .confirmationDialog("Post this comment on #\(String(pr.number))?", isPresented: $isAsking) {
                Button("Post Comment") { Task { await store.ping(pr) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(pr.pingText(viewer: viewer))
            }
        case .sending:
            ProgressView().controlSize(.small)
        case .pinged(let time, let isSure):
            Label(isSure ? "Pinged \(ago(time, now: now))" : "Ping may have been sent", systemImage: isSure ? "checkmark" : "questionmark.circle")
                .foregroundStyle(.secondary)
                .help("You can ping again after 2 days without activity")
        }
    }
}

private struct PingError: View {
    @Environment(DashboardStore.self) private var store
    let pr: PullRequest

    var body: some View {
        if let error = store.pingErrors[pr.id] {
            Label("Ping failed: \(error)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        } else if case .pinged(let time, isSure: false) = store.pingState(of: pr) {
            Text("GitHub didn’t answer in time. Open the PR to see if the comment is there. You can ping again after \(reminderTime(time + DashboardStore.timeBetweenPings)).")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
