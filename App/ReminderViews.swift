import DashboardCore
import SwiftUI

// MARK: - Setting a reminder

/// The times a reminder can have. The store is passed in, because the menu bar has no environment.
struct ReminderTimes: View {
    @Environment(\.openWindow) private var openWindow
    let reminders: ReminderStore
    let subject: ReminderSubject
    /// The entry of the history that the new reminder takes the place of.
    var replacing: Reminder.ID?
    /// Runs before the sheet for a custom time opens.
    var willCustomize: () -> Void = {}

    var body: some View {
        ForEach(ReminderPreset.allCases, id: \.self) { preset in
            Button(preset.title) {
                Task {
                    await reminders.set(subject, preset, replacing: replacing)
                    if reminders.problem != nil { showItsWindow() }
                }
            }
        }
        Divider()
        Button("Custom…") {
            willCustomize()
            reminders.customizing = .init(subject, replacing: replacing)
            showItsWindow()
        }
    }

    /// The sheet and the messages show in the window of the subject, also when the person asked from the
    /// reminders panel or that window was closed.
    private func showItsWindow() {
        if subject.window != .dashboard { openWindow(id: subject.window.rawValue) }
    }
}

struct ReminderMenuItems: View {
    let reminders: ReminderStore
    let subject: ReminderSubject

    var body: some View {
        ReminderTimes(reminders: reminders, subject: subject)
        if let reminder = reminders.upcoming(for: subject.id) {
            Divider()
            Button("Delete Reminder for \(reminderTime(reminder.dueAt))") { Task { await reminders.remove(reminder.id) } }
        }
    }
}

struct RemindMenu: View {
    let reminders: ReminderStore
    let subject: ReminderSubject

    var body: some View {
        Menu {
            ReminderMenuItems(reminders: reminders, subject: subject)
        } label: {
            Label("Remind Me", systemImage: "alarm")
        }
    }
}

/// The menu bar's way to what is otherwise in context menus.
struct ReminderCommands: Commands {
    let dashboard: DashboardStore
    let reminders: ReminderStore

    var body: some Commands {
        CommandMenu("Reminders") {
            Menu("Remind Me About This PR") {
                if let pr = dashboard.selectedPR { ReminderMenuItems(reminders: reminders, subject: ReminderSubject(pr)) }
            }
            .disabled(dashboard.selectedPR == nil)
            Menu("Remind Me About This Repository") {
                if let repository = dashboard.selectedRepository, let owner = dashboard.snapshot?.owner {
                    ReminderMenuItems(reminders: reminders, subject: ReminderSubject(repository, owner: owner))
                }
            }
            .disabled(dashboard.selectedRepository == nil)
        }
    }
}

struct CustomReminderSheet: View {
    private enum Mode { case after, at }

    @Environment(ReminderStore.self) private var reminders
    @Environment(\.dismiss) private var dismiss
    let request: ReminderStore.Customizing
    @State private var mode = Mode.after
    /// Text, because a number field gives its value only once the person leaves it, so Return would use the old one.
    @State private var amountText = "2"
    @State private var unit = ReminderUnit.hours
    @State private var date = ReminderPreset.tomorrowMorning.date(from: .now)

    private static let amounts = 1...999

    private var subject: ReminderSubject { request.subject }

    private var amount: Int? { Int(amountText.trimmingCharacters(in: .whitespaces)).flatMap { Self.amounts.contains($0) ? $0 : nil } }

    private var dueAt: Date? {
        switch mode {
        case .after: amount.map { unit.date($0, from: .now) }
        case .at: date > .now ? date : nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Remind Me About \(subject.name)").font(.headline).lineLimit(3)
                // The name of a note or a news item is its title already.
                if subject.kind == .pullRequest || subject.jira != nil, let title = subject.title {
                    Text(oneLine(title)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Picker("When", selection: $mode) {
                Text("After a while").tag(Mode.after)
                Text("On a date").tag(Mode.at)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch mode {
            case .after:
                HStack(spacing: 6) {
                    Text("In")
                    TextField("Amount", text: $amountText)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 56)
                    Stepper("Amount", value: Binding(get: { amount ?? 1 }, set: { amountText = String($0) }), in: Self.amounts).labelsHidden()
                    Picker("Unit", selection: $unit) {
                        ForEach(ReminderUnit.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            case .at:
                DatePicker("Date and time", selection: $date, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Set Reminder", action: set)
                    .keyboardShortcut(.defaultAction)
                    .disabled(dueAt == nil)
            }
        }
        .padding(20)
        .frame(width: 340)
        .onAppear {
            if let reminder = reminders.upcoming(for: subject.id) {
                mode = .at
                date = reminder.dueAt
            }
        }
    }

    private func set() {
        guard let dueAt else { return }
        dismiss()
        Task { await reminders.set(subject, at: dueAt, replacing: request.replacing) }
    }
}

// MARK: - Seeing reminders

/// Marks what has a reminder that is to come, or that went off and is unread.
struct ReminderMark: View {
    @Environment(ReminderStore.self) private var reminders
    let id: ReminderSubject.ID

    var body: some View {
        if let text = reminderStatus(of: id, in: reminders) {
            let isUnread = reminders.unread(for: id) != nil
            Image(systemName: isUnread ? "alarm.fill" : "alarm")
                .imageScale(.small)
                .rowColor(isUnread ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                .help(text)
                .accessibilityLabel(text)
        }
    }
}

/// The same in words, for the page of what has the reminder.
struct ReminderStatusLine: View {
    @Environment(ReminderStore.self) private var reminders
    let id: ReminderSubject.ID

    var body: some View {
        if let status = reminderStatus(of: id, in: reminders) {
            HStack(spacing: 6) {
                ReminderMark(id: id)
                Text(status).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(status)
        }
    }
}

/// The alarm clock in the toolbar, with the number of unread reminders.
struct RemindersButton: View {
    @Environment(ReminderStore.self) private var reminders
    @State private var isOpen = false

    var body: some View {
        let unread = reminders.unreadCount
        let label = unread > 0 ? "Reminders, \(unread) unread" : "Reminders"

        Button { isOpen.toggle() } label: {
            HStack(spacing: 3) {
                Image(systemName: unread > 0 ? "alarm.fill" : "alarm")
                if unread > 0 { Text(unread, format: .number).monospacedDigit().fontWeight(.semibold) }
            }
            .foregroundStyle(unread > 0 ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
        }
        .help(label)
        .accessibilityLabel(label)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            RemindersPanel(tab: unread > 0 ? .history : .upcoming) { isOpen = false }
        }
    }
}

struct RemindersPanel: View {
    enum Tab { case upcoming, history }

    @Environment(ReminderStore.self) private var reminders
    @State var tab: Tab
    /// What was unread when the history was entered. It is read by then, but still pointed out.
    @State private var new: Set<Reminder.ID> = []
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $tab) {
                Text(title("Upcoming", reminders.upcoming.count)).tag(Tab.upcoming)
                Text(title("History", reminders.unreadCount)).tag(Tab.history)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)
            Divider()
            switch tab {
            case .upcoming:
                ReminderList(reminders: reminders.upcoming, emptyTitle: "No reminders", emptyText: "Right-click a PR, a repository, a note, a news item or a work item and choose Remind Me.") {
                    UpcomingRow(reminder: $0, close: close)
                }
            case .history:
                ReminderList(reminders: reminders.history, emptyTitle: "No history", emptyText: "Reminders that went off stay here for 90 days.") {
                    HistoryRow(reminder: $0, isNew: new.contains($0.id), close: close)
                }
                if !reminders.history.isEmpty {
                    Divider()
                    HStack {
                        Spacer()
                        Button("Clear History") { Task { await reminders.clearHistory() } }.controlSize(.small)
                    }
                    .padding(10)
                }
            }
        }
        .frame(width: 400)
        .task(id: tab) { new = tab == .history ? await reminders.enterHistory() : [] }
    }

    private func title(_ name: String, _ count: Int) -> String { count > 0 ? "\(name) (\(count))" : name }
}

private struct ReminderList<Row: View>: View {
    let reminders: [Reminder]
    let emptyTitle: String
    let emptyText: String
    @ViewBuilder let row: (Reminder) -> Row

    var body: some View {
        if reminders.isEmpty {
            ContentUnavailableView(emptyTitle, systemImage: "alarm", description: Text(emptyText))
                .frame(height: 190)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(reminders) { reminder in
                        row(reminder)
                        if reminder.id != reminders.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
            }
            .frame(height: min(CGFloat(reminders.count) * 72 + 8, 420))
        }
    }
}

private struct UpcomingRow: View {
    @Environment(ReminderStore.self) private var reminders
    let reminder: Reminder
    let close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ReminderSummary(reminder: reminder, close: close)
            Menu("Change") {
                ReminderTimes(reminders: reminders, subject: reminder.subject, willCustomize: close)
            }
            .fixedSize()
            .accessibilityLabel("Change the reminder for \(reminder.subject.name)")
            Button("Delete") { Task { await reminders.remove(reminder.id) } }
                .accessibilityLabel("Delete the reminder for \(reminder.subject.name)")
        }
        .controlSize(.small)
        .frame(height: 71)
    }
}

private struct HistoryRow: View {
    @Environment(ReminderStore.self) private var reminders
    let reminder: Reminder
    let isNew: Bool
    let close: () -> Void

    private var state: String? { reminder.isRead ? (isNew ? "New" : nil) : "Unread" }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(.tint)
                .frame(width: 8, height: 8)
                .opacity(reminder.isRead ? (isNew ? 0.4 : 0) : 1)
                .help(state ?? "")
                .accessibilityHidden(true)
            ReminderSummary(reminder: reminder, state: state, close: close)
            Menu("Remind Again") {
                ReminderTimes(reminders: reminders, subject: reminder.subject, replacing: reminder.id, willCustomize: close)
            }
            .fixedSize()
            .accessibilityLabel("Remind again about \(reminder.subject.name)")
        }
        .controlSize(.small)
        .frame(height: 71)
        .contentShape(.rect)
        .contextMenu { readButton }
        .accessibilityAction(named: readTitle) { toggleRead() }
    }

    private var readTitle: String { reminder.isRead ? "Mark as Unread" : "Mark as Read" }
    private var readButton: some View { Button(readTitle, action: toggleRead) }

    private func toggleRead() {
        Task { await reminders.setRead(!reminder.isRead, reminder.id) }
    }
}

/// What a reminder is about, and when. A click shows it: a PR or repository in the dashboard, a note in
/// the Notes window, a work item in the Jira window, and the page of a news item in the browser.
private struct ReminderSummary: View {
    @Environment(DashboardStore.self) private var dashboard
    @Environment(NoteStore.self) private var notes
    @Environment(NewsStore.self) private var news
    @Environment(JiraStore.self) private var jira
    @Environment(\.openWindow) private var openWindow
    let reminder: Reminder
    var state: String?
    let close: () -> Void

    private var subject: ReminderSubject { reminder.subject }

    var body: some View {
        Button(action: show) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.medium)).lineLimit(1)
                Text(detail).lineLimit(1)
                Text(reminderTime(reminder.dueAt)).foregroundStyle(.secondary)
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityValue(state ?? "")
    }

    /// A note shows the title it has now, which may differ from the one the reminder saved.
    private var name: String {
        if case .note(let id) = subject.kind, let note = notes.note(id) { return note.title }
        return subject.name
    }

    private var detail: String {
        switch subject.kind {
        case .repository: "Repository of \(subject.owner)"
        case .pullRequest, .jira: oneLine(subject.title ?? "")
        case .note: "Note"
        case .news(let item): item.source
        }
    }

    private var help: String {
        switch subject.kind {
        case .repository, .pullRequest: "Show \(subject.id)"
        case .note: "Show the note"
        case .news: "Open in the browser"
        case .jira: "Show \(subject.name)"
        }
    }

    private func show() {
        close()
        switch subject.kind {
        case .repository, .pullRequest:
            dashboard.show(subject)
        case .note(let note):
            notes.reveal(note, name: subject.name)
            openWindow(id: "notes")
        case .news(let item):
            if let page = subject.url { news.open(page, of: item.id) }
        case .jira:
            jira.show(subject)
            openWindow(id: "jira")
        }
    }
}

// MARK: - What can go wrong

extension View {
    /// The sheet and the messages of the reminders that belong to this window.
    func reminderDialogs(_ reminders: ReminderStore, for window: AppWindow) -> some View {
        modifier(ReminderDialogs(reminders: reminders, window: window))
    }

    /// The message for a PR or a repository that a reminder asked for, and that the dashboard doesn't have.
    func notFoundAlert(_ dashboard: DashboardStore) -> some View {
        modifier(NotFoundAlert(dashboard: dashboard))
    }

    /// The message for a note that a reminder asked for, and that is gone.
    func noteNotFoundAlert(_ notes: NoteStore) -> some View {
        modifier(NoteNotFoundAlert(notes: notes))
    }
}

private struct ReminderDialogs: ViewModifier {
    @Environment(\.openURL) private var openURL
    @Bindable var reminders: ReminderStore
    let window: AppWindow

    func body(content: Content) -> some View {
        content
            .sheet(item: customizing) { CustomReminderSheet(request: $0) }
            .alert(problemTitle, isPresented: showsProblem, presenting: reminders.problem) { problem in
                if problem == .notAllowed {
                    Button("Open System Settings") { openURL(Self.notificationSettings) }
                    Button("Cancel", role: .cancel) {}
                }
            } message: { problem in
                switch problem {
                case .notAllowed: Text("Turn on notifications for Tug in System Settings, then set the reminder again.")
                case .failed(let reason): Text(reason)
                }
            }
    }

    /// The custom time the person asked for, when it belongs to this window.
    private var customizing: Binding<ReminderStore.Customizing?> {
        Binding(
            get: { reminders.customizing.flatMap { $0.subject.window == window ? $0 : nil } },
            set: { reminders.customizing = $0 }
        )
    }

    /// A problem without a subject belongs to the dashboard.
    private var showsProblem: Binding<Bool> {
        Binding(
            get: { reminders.problem != nil && (reminders.problemSubject?.window ?? .dashboard) == window },
            set: { if !$0 { reminders.problem = nil } }
        )
    }

    private var problemTitle: String {
        reminders.problem == .notAllowed ? "Reminders need notifications" : "Can’t set the reminder"
    }

    private static var notificationSettings: URL {
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")!
    }
}

private struct NotFoundAlert: ViewModifier {
    @Environment(\.openURL) private var openURL
    @Bindable var dashboard: DashboardStore

    func body(content: Content) -> some View {
        content
            .alert(
                "Can’t find \(dashboard.notFound?.name ?? "")",
                isPresented: Binding(get: { dashboard.notFound != nil }, set: { if !$0 { dashboard.notFound = nil } }),
                presenting: dashboard.notFound
            ) { subject in
                if let url = subject.url { Button("Open in Browser") { openURL(url) } }
                Button("OK", role: .cancel) {}
            } message: { subject in
                Text(subject.number == nil
                    ? "It isn’t among the repositories of \(subject.owner) that you can read. It may be archived or renamed."
                    : "It isn’t among the open PRs of \(subject.repo). It may be merged or closed.")
            }
    }
}

private struct NoteNotFoundAlert: ViewModifier {
    @Bindable var notes: NoteStore

    func body(content: Content) -> some View {
        content
            .alert(
                "Can’t find the note",
                isPresented: Binding(get: { notes.notFound != nil }, set: { if !$0 { notes.notFound = nil } }),
                presenting: notes.notFound
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { name in
                Text("“\(name)” may have been deleted.")
            }
    }
}

// MARK: - Text

extension ReminderPreset {
    var title: String {
        switch self {
        case .in30Minutes: "In 30 Minutes"
        case .in1Hour: "In 1 Hour"
        case .in3Hours: "In 3 Hours"
        case .tomorrowMorning: "Tomorrow at \(clockTime(date(from: .now)))"
        case .in3Days: "In 3 Days"
        }
    }
}

extension ReminderUnit {
    var title: String {
        switch self {
        case .minutes: "minutes"
        case .hours: "hours"
        case .days: "days"
        }
    }
}

/// Nil without a reminder that is to come or unread.
@MainActor func reminderStatus(of id: ReminderSubject.ID, in reminders: ReminderStore) -> String? {
    if let unread = reminders.unread(for: id) { return "Reminder went off: \(reminderTime(unread.dueAt))" }
    return reminders.upcoming(for: id).map { "Reminder: \(reminderTime($0.dueAt))" }
}

/// "Today at 15:30", "Tomorrow at 9:00", "12 Dec 2026 at 9:00".
func reminderTime(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    formatter.doesRelativeDateFormatting = true
    return formatter.string(from: date)
}
