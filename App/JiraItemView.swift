import AppKit
import DashboardCore
import NotesFeature
import RemindersFeature
import SwiftUI

/// The selected work item: what it is about, and its comments.
struct JiraItemView: View {
    @Environment(JiraStore.self) private var jira
    @Environment(ReminderStore.self) private var reminders
    @Environment(NoteStore.self) private var notes
    @Environment(ActionStore.self) private var actions
    @Environment(ActionRunner.self) private var runner
    @Environment(\.openWindow) private var openWindow
    let page: JiraStore.Page
    /// The page opens at the newest mention only once: later, the person reads where they are.
    @State private var hasScrolled = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // "20 min ago" stays right while the window is open.
                TimelineView(.everyMinute) { time in
                    VStack(alignment: .leading, spacing: 24) {
                        header(now: time.date)
                        buttons
                        if let problem = page.problem { ItemProblem(problem: problem) }
                        if let item = page.item { description(of: item) }
                        comments(now: time.date)
                    }
                    .padding(24)
                    .frame(maxWidth: 720, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .onChange(of: page.comments == nil, initial: true) { _, isMissing in
                guard !isMissing, !hasScrolled, let focus = page.focus else { return }
                hasScrolled = true
                // The rows need their places first.
                Task { proxy.scrollTo(focus, anchor: .center) }
            }
        }
        .task(id: jira.itemTrigger) { await jira.readItem() }
    }

    private func header(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let title = page.title {
                    Text("\(Text(title).bold()) \(Text(page.key.description).foregroundStyle(.secondary))")
                } else {
                    Text(page.key.description).bold()
                }
            }
            .font(.title2)
            .textSelection(.enabled)
            if let item = page.item {
                HStack(spacing: 14) {
                    JiraFacts(item: item)
                    Label(item.type, systemImage: item.typeSymbol).labelStyle(JiraFactStyle())
                }
                .foregroundStyle(.secondary)
                .lineLimit(1)
                Text(people(of: item, now: now)).foregroundStyle(.secondary)
            }
        }
    }

    /// "Reported by Ann Lee · Assigned to Ben Ortiz · Updated 20 min ago".
    private func people(of item: Tracker.WorkItem, now: Date) -> String {
        let shown = jira.person?.id ?? jira.me?.id
        let assignee = item.assignee.map { "Assigned to \($0.name)" } ?? "Not assigned"
        return [
            item.reporter.map { "Reported by \($0.name)" },
            // That it is theirs is why it shows.
            shown != nil && item.assignee?.id == shown ? nil : assignee,
            item.details.map { "Updated \(ago($0.updatedAt, now: now))" },
        ].compactMap(\.self).joined(separator: " · ")
    }

    private var buttons: some View {
        VStack(alignment: .leading, spacing: 8) {
            // In a narrow window, two rows.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    firstButtons
                    moreButtons
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) { firstButtons }
                    HStack(spacing: 10) { moreButtons }
                }
            }
            .controlSize(.large)
            if let item = page.item { ReminderStatusLine(reminders: reminders, id: ReminderSubject.id(ofJira: item)) }
        }
    }

    @ViewBuilder private var firstButtons: some View {
        if let url = page.url {
            Button { jira.open(url, page.key) } label: {
                Label("Open in Browser", systemImage: "arrow.up.right")
            }
            .keyboardShortcut("o")
        }
        if let item = page.item { RemindMenu(reminders: reminders, subject: ReminderSubject(item)).fixedSize() }
    }

    @ViewBuilder private var moreButtons: some View {
        if let item = page.item {
            Button {
                notes.add(text: item.noteText)
                openWindow(id: "notes")
            } label: {
                Label("Make a Note", systemImage: "note.text")
            }
            Menu {
                RunActionItems(target: .jira(item, comments: jira), actions: actions, runner: runner)
            } label: {
                Label("Run Action", systemImage: "terminal")
            }
            .fixedSize()
        }
    }

    private func description(of item: Tracker.WorkItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Description").font(.headline)
            if let text = item.description {
                Text(text).textSelection(.enabled)
            } else {
                Text("No description").foregroundStyle(.secondary)
            }
        }
    }

    private func comments(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let comments = page.comments {
                HStack(spacing: 6) {
                    Text("Comments").font(.headline)
                    if !comments.isEmpty { Text(comments.count, format: .number).foregroundStyle(.secondary) }
                }
                if comments.isEmpty { Text("No comments").foregroundStyle(.secondary) }
                if comments.count >= 100 { Text("These are the newest 100 comments.").foregroundStyle(.secondary) }
                ForEach(comments) { JiraCommentRow(comment: $0, isMention: jira.isMention($0), now: now) }
            } else if page.problem == nil {
                Text("Comments").font(.headline)
                ProgressView().controlSize(.small)
            }
        }
    }
}

/// Why the work item couldn't be read. What Tug knew before stays below it.
private struct ItemProblem: View {
    @Environment(JiraStore.self) private var jira
    let problem: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .textSelection(.enabled)
            Button("Try Again") { jira.refresh() }.disabled(jira.isReading)
        }
    }
}

private struct JiraCommentRow: View {
    let comment: Tracker.Comment
    /// Whether it mentions the person whose work shows.
    let isMention: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(comment.authorName).fontWeight(.semibold)
                Text(ago(comment.createdAt, now: now)).foregroundStyle(.secondary)
            }
            .font(.callout)
            ExpandableText(text: comment.body.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        .overlay { if isMention { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 1.5) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isMention ? "Mention" : "")
    }
}

/// What a person can do with a work item, for a right-click on its row. The stores go in as values, as in every other menu of the app.
struct JiraItemMenu: View {
    @Environment(\.openWindow) private var openWindow
    let item: Tracker.WorkItem
    /// From a mention, the page opens at its comment.
    let url: URL
    /// Only for a mention of me.
    var isNew: Bool?
    let jira: JiraStore
    let reminders: ReminderStore
    let notes: NoteStore
    let actions: ActionStore
    let runner: ActionRunner

    var body: some View {
        Button("Open in Browser") { jira.open(url, item.key) }
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
        }
        if let isNew {
            Divider()
            Button(isNew ? "Mark as Read" : "Mark as Unread") { jira.setRead(isNew, item.key) }
        }
        Divider()
        Menu("Remind Me") { ReminderMenuItems(reminders: reminders, subject: ReminderSubject(item)) }
        Button("Make a Note") {
            notes.add(text: item.noteText)
            openWindow(id: "notes")
        }
        Menu("Run Action") { RunActionItems(target: .jira(item, comments: jira), actions: actions, runner: runner) }
    }
}

// MARK: - The words and symbols of Jira

/// The status and the priority of a work item.
struct JiraFacts: View {
    let item: Tracker.WorkItem

    var body: some View {
        Label(item.status.name, systemImage: item.status.category.symbol).labelStyle(JiraFactStyle())
        if let priority = item.priority {
            if let symbol = Self.symbol(ofPriority: priority) {
                Label(priority, systemImage: symbol).labelStyle(JiraFactStyle())
            } else {
                Text(priority)
            }
        }
    }

    /// Of Jira's own names. A project can have others, and in any language: those show without a symbol.
    private static func symbol(ofPriority name: String) -> String? {
        switch name.lowercased() {
        case "highest": "arrow.up"
        case "high": "chevron.up"
        case "medium": "equal"
        case "low": "chevron.down"
        case "lowest": "arrow.down"
        default: nil
        }
    }
}

/// A symbol close to its word.
struct JiraFactStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small).accessibilityHidden(true)
            configuration.title
        }
    }
}

extension Tracker.Status.Category {
    fileprivate var symbol: String {
        switch self {
        case .toDo: "circle"
        case .inProgress: "circle.lefthalf.filled"
        case .done: "checkmark.circle"
        }
    }
}

extension Tracker.WorkItem {
    /// Of Jira's own types. A project can have others, and in any language.
    var typeSymbol: String {
        switch type.lowercased() {
        case "bug": "ladybug"
        case "task": "checkmark.square"
        case "story": "bookmark"
        case "epic": "bolt"
        case "subtask", "sub-task": "square.on.square"
        default: "doc.text"
        }
    }
}
