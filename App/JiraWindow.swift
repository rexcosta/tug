import AppKit
import DashboardCore
import SwiftUI

/// The open work of a person in Jira, and the comments that mention them. It needs no GitHub, so it works while the dashboard shows
/// the setup steps.
struct JiraWindow: View {
    @Environment(JiraStore.self) private var jira
    @Environment(ReminderStore.self) private var reminders
    @Environment(ActionRunner.self) private var runner

    var body: some View {
        Group {
            if let problem = jira.setupProblem {
                JiraSetupView(problem: problem)
            } else {
                NavigationSplitView {
                    JiraList()
                        .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 520)
                } detail: {
                    JiraDetail()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Jira")
        .navigationSubtitle(jira.readAt.map { "Updated \(clockTime($0))" } ?? "")
        .attachesWindowOpener()
        // Tells ⌘R that this window is in front.
        .focusedSceneValue(jira)
        .task(id: jira.readTrigger) { await jira.keepFresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in jira.cameToFront() }
        // acli would go on waiting for the browser after the app has quit.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in jira.cancelLogin() }
        .onDisappear { jira.leave() }
        .reminderDialogs(reminders, for: .jira)
        .actionDialogs(runner, for: .jira)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { jira.refresh() } label: {
                    if jira.isReading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(jira.isReading || jira.setupProblem != nil)
                .help("Refresh (⌘R). While this window is open, Tug also reads Jira every 10 minutes.")
            }
        }
    }
}

extension JiraStore {
    /// Nothing of the shown person is there yet.
    fileprivate var isEmpty: Bool { work(in: .toDo) == nil && mentions == nil && unreadable == nil }

    /// Opens a work item in the browser. My mention on it then counts as read.
    func open(_ url: URL, _ key: Tracker.WorkItemKey) {
        NSWorkspace.shared.open(url)
        // The site comes from the page: a reminder can be about another one than that of the login.
        markAsOpened(.init(site: url.host() ?? "", key: key.description))
    }
}

// MARK: - The lists

private struct JiraList: View {
    @Environment(JiraStore.self) private var jira

    var body: some View {
        // "20 min ago" stays right while the window is open.
        TimelineView(.everyMinute) { time in
            List(selection: selection) {
                if !jira.isEmpty {
                    MentionSection(now: time.date)
                    WorkSection(title: "In Progress", category: .inProgress, none: "Nothing in progress")
                    WorkSection(title: "To Do", category: .toDo, none: "Nothing to do")
                    if jira.isWorkCut { ListNote("These are the 100 that changed last.") }
                }
            }
        }
        // Another person starts at the top.
        .id(jira.person?.id)
        .overlay { if jira.isEmpty, jira.isReading { ProgressView() } }
        .safeAreaInset(edge: .top, spacing: 0) { PersonMenu() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let refreshProblem { RefreshErrorBar(message: refreshProblem, lastGood: jira.readAt) }
        }
    }

    /// A work item that left the lists, such as one that is done, stays on the right side. So the list can't select nothing.
    private var selection: Binding<JiraStore.Selection?> {
        Binding(get: { jira.selection }, set: { if let row = $0 { jira.selection = row } })
    }

    /// Of a part that shows its rows of the time before. The others say themselves why they are empty.
    private var refreshProblem: String? {
        (jira.work(in: .toDo) == nil ? nil : jira.workProblem) ?? (jira.mentions == nil ? nil : jira.mentionsProblem)
    }
}

/// Whose work shows.
private struct PersonMenu: View {
    @Environment(JiraStore.self) private var jira
    @State private var isLooking = false

    var body: some View {
        Menu {
            Picker("Person", selection: person) {
                Text(myName).tag(Tracker.User.ID?.none)
                ForEach(jira.people) { Text($0.name).tag(Tracker.User.ID?.some($0.id)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("Someone Else…") { isLooking = true }
        } label: {
            Text(jira.person?.name ?? myName)
        }
        .help("Show the work and the mentions of someone else")
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .sheet(isPresented: $isLooking) { JiraPersonSheet() }
    }

    private var myName: String { jira.me.map { "\($0.name) (me)" } ?? "Me" }

    private var person: Binding<Tracker.User.ID?> {
        Binding(get: { jira.person?.id }, set: { id in jira.show(jira.people.first { $0.id == id }) })
    }
}

private struct MentionSection: View {
    @Environment(JiraStore.self) private var jira
    let now: Date

    var body: some View {
        Section {
            if let mentions = jira.mentions {
                ForEach(mentions) { mention in
                    MentionRow(mention: mention, now: now)
                        .tag(JiraStore.Selection.mention(mention.id))
                }
            } else if let problem = jira.mentionsProblem {
                ListNote(problem, isProblem: true)
            } else if jira.isReading, jira.unreadable == nil {
                ProgressView().controlSize(.small)
            }
            if jira.hasNoMentions { ListNote("No comments mention \(jira.person?.name ?? "you") in the last 30 days") }
            if let unreadable = jira.unreadable {
                ListNote(
                    "Can’t read the comments of \(unreadable.count == 1 ? "1 work item" : "\(unreadable.count) work items"): \(unreadable.reason)",
                    isProblem: true
                )
            }
            if jira.mayMissMentions {
                ListNote("Some mentions may be missing, because Jira gives Tug at most 100 work items, and 100 comments of each.")
            }
        } header: {
            SectionTitle("Mentions", detail: jira.person == nil && jira.newCount > 0 ? "\(jira.newCount) new" : nil)
        }
    }
}

private struct MentionRow: View {
    @Environment(JiraStore.self) private var jira
    @Environment(ReminderStore.self) private var reminders
    @Environment(NoteStore.self) private var notes
    @Environment(ActionStore.self) private var actions
    @Environment(ActionRunner.self) private var runner
    let mention: JiraMention
    let now: Date

    private var isNew: Bool { jira.isNew(mention) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .frame(width: 8, height: 8)
                .rowColor(.tint)
                .opacity(isNew ? 1 : 0)
                .frame(width: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(mention.newest.authorName).fontWeight(.semibold)
                    Text(ago(mention.newest.createdAt, now: now)).foregroundStyle(.secondary).layoutPriority(1)
                    Spacer(minLength: 0)
                    ReminderMark(id: ReminderSubject.id(ofJira: mention.item))
                }
                .lineLimit(1)
                Text(oneLine(mention.newest.body, max: 300)).lineLimit(2)
                HStack {
                    Text("\(mention.id.description) · \(mention.item.summary)")
                    Spacer(minLength: 10)
                    if mention.comments.count > 1 { Text("\(mention.comments.count) mentions").fixedSize() }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .help(mention.item.summary)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isNew ? "New" : "")
        .contextMenu {
            JiraItemMenu(
                item: mention.item, url: mention.url, isNew: jira.person == nil ? isNew : nil,
                jira: jira, reminders: reminders, notes: notes, actions: actions, runner: runner
            )
        }
    }
}

private struct WorkSection: View {
    @Environment(JiraStore.self) private var jira
    let title: String
    let category: Tracker.Status.Category
    let none: String

    var body: some View {
        let items = jira.work(in: category)

        Section {
            if let items {
                if items.isEmpty { ListNote(none) }
                ForEach(items) { item in
                    WorkRow(item: item)
                        .tag(JiraStore.Selection.work(item.key))
                }
            } else if let problem = jira.workProblem {
                ListNote(problem, isProblem: true)
            } else if jira.isReading {
                ProgressView().controlSize(.small)
            }
        } header: {
            SectionTitle(title, detail: items.flatMap { $0.isEmpty ? nil : $0.count.formatted() })
        }
    }
}

private struct WorkRow: View {
    @Environment(JiraStore.self) private var jira
    @Environment(ReminderStore.self) private var reminders
    @Environment(NoteStore.self) private var notes
    @Environment(ActionStore.self) private var actions
    @Environment(ActionRunner.self) private var runner
    let item: Tracker.WorkItem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: item.typeSymbol)
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .help(item.type)
                .accessibilityLabel(item.type)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.summary).lineLimit(2)
                HStack(spacing: 10) {
                    Text(item.key.description)
                    JiraFacts(item: item)
                    Spacer(minLength: 0)
                    ReminderMark(id: ReminderSubject.id(ofJira: item))
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .help(item.summary)
        .accessibilityElement(children: .combine)
        .contextMenu {
            JiraItemMenu(item: item, url: item.url, jira: jira, reminders: reminders, notes: notes, actions: actions, runner: runner)
        }
    }
}

private struct SectionTitle: View {
    let title: String
    let detail: String?

    init(_ title: String, detail: String?) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if let detail { Text(detail).monospacedDigit() }
        }
        .padding(.trailing, 10)
    }
}

/// A line that is no row.
private struct ListNote: View {
    let text: String
    let isProblem: Bool

    init(_ text: String, isProblem: Bool = false) {
        self.text = text
        self.isProblem = isProblem
    }

    var body: some View {
        Group {
            if isProblem { Label(text, systemImage: "exclamationmark.triangle") } else { Text(text) }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        // A list like this one cuts the text of a label after its first line.
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .selectionDisabled()
    }
}

// MARK: - The right side

/// The selected work item, or why there is none.
private struct JiraDetail: View {
    @Environment(JiraStore.self) private var jira

    var body: some View {
        if let page = jira.page {
            JiraItemView(page: page)
                // Another row starts at its own place.
                .id(jira.selection)
        } else if !jira.isEmpty {
            ContentUnavailableView("Nothing Selected", systemImage: "checklist", description: Text("Select a mention or a work item."))
        } else if let problem = jira.workProblem ?? jira.mentionsProblem {
            ContentUnavailableView {
                Label("Can’t Read Jira", systemImage: "exclamationmark.triangle")
            } description: {
                Text(problem).textSelection(.enabled)
            } actions: {
                Button("Try Again") { jira.refresh() }.disabled(jira.isReading)
            }
        } else {
            // The list beside it shows that Tug reads.
            Color.clear
        }
    }
}
