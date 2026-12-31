import Shared
import SwiftUI

// MARK: - Setting a reminder

struct CustomReminderSheet: View {
    private enum Mode { case after, at }

    @Environment(\.dismiss) private var dismiss
    let reminders: ReminderStore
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

/// The alarm clock in the toolbar, with the number of unread reminders.
public struct RemindersButton: View {
    let reminders: ReminderStore
    /// The title that a note has now. Nil when the note is gone.
    let noteTitle: (UUID) -> String?
    /// Shows what a reminder is about.
    let show: (ReminderSubject) -> Void
    @State private var isOpen = false

    public init(reminders: ReminderStore, noteTitle: @escaping (UUID) -> String?, show: @escaping (ReminderSubject) -> Void) {
        self.reminders = reminders
        self.noteTitle = noteTitle
        self.show = show
    }

    public var body: some View {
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
            RemindersPanel(reminders: reminders, tab: unread > 0 ? .history : .upcoming, noteTitle: noteTitle, show: show) { isOpen = false }
        }
    }
}

struct RemindersPanel: View {
    enum Tab { case upcoming, history }

    let reminders: ReminderStore
    @State var tab: Tab
    /// What was unread when the history was entered. It is read by then, but still pointed out.
    @State private var new: Set<Reminder.ID> = []
    let noteTitle: (UUID) -> String?
    let show: (ReminderSubject) -> Void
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
                    UpcomingRow(reminder: $0, noteTitle: noteTitle, show: show, close: close)
                }
            case .history:
                ReminderList(reminders: reminders.history, emptyTitle: "No history", emptyText: "Reminders that went off stay here for 90 days.") {
                    HistoryRow(reminder: $0, isNew: new.contains($0.id), noteTitle: noteTitle, show: show, close: close)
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
        .environment(reminders)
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
    let noteTitle: (UUID) -> String?
    let show: (ReminderSubject) -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ReminderSummary(reminder: reminder, noteTitle: noteTitle, show: show, close: close)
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
    let noteTitle: (UUID) -> String?
    let show: (ReminderSubject) -> Void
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
            ReminderSummary(reminder: reminder, state: state, noteTitle: noteTitle, show: show, close: close)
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

/// What a reminder is about, and when. A click shows it.
struct ReminderSummary: View {
    let reminder: Reminder
    var state: String?
    let noteTitle: (UUID) -> String?
    let show: (ReminderSubject) -> Void
    let close: () -> Void

    private var subject: ReminderSubject { reminder.subject }

    var body: some View {
        Button {
            close()
            show(subject)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(subject.name(noteTitle: noteTitle)).font(.body.weight(.medium)).lineLimit(1)
                Text(reminder.detail).lineLimit(1)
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

    private var help: String {
        switch subject.kind {
        case .repository, .pullRequest: "Show \(subject.id)"
        case .note: "Show the note"
        case .news: "Open in the browser"
        case .jira: "Show \(subject.name)"
        case .event: "Show the event"
        }
    }
}

// MARK: - What can go wrong

extension View {
    /// The sheet and the messages of the reminders that belong to this window.
    public func reminderDialogs(_ reminders: ReminderStore, where belongsHere: @escaping (ReminderSubject) -> Bool) -> some View {
        modifier(ReminderDialogs(reminders: reminders, belongsHere: belongsHere))
    }
}

struct ReminderDialogs: ViewModifier {
    @Environment(\.openURL) private var openURL
    @Bindable var reminders: ReminderStore
    let belongsHere: (ReminderSubject) -> Bool

    func body(content: Content) -> some View {
        content
            .sheet(item: customizing) { CustomReminderSheet(reminders: reminders, request: $0) }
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
    var customizing: Binding<ReminderStore.Customizing?> {
        Binding(
            get: { reminders.customizing.flatMap { belongsHere($0.subject) ? $0 : nil } },
            set: { reminders.customizing = $0 }
        )
    }

    var showsProblem: Binding<Bool> {
        Binding(
            get: { reminders.problem != nil && reminders.problemSubject.map(belongsHere) == true },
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

// MARK: - Text

extension ReminderSubject {
    /// A note shows the title it has now, which may differ from the one the reminder saved.
    func name(noteTitle: (UUID) -> String?) -> String {
        if case .note(let id) = kind, let title = noteTitle(id) { return title }
        return name
    }
}

extension Reminder {
    /// What says more than the name of the subject, such as the title of a PR, or which one it is of an event.
    var detail: String {
        switch subject.kind {
        case .repository: "Repository of \(subject.owner)"
        case .pullRequest, .jira: oneLine(subject.title ?? "")
        case .note: "Note"
        case .news(let item): item.source
        case .event(let event): rule?.title(for: event.time) ?? ""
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
