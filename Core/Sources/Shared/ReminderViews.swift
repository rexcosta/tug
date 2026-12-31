import SwiftUI

/// The times a reminder can have.
public struct ReminderTimes: View {
    let reminders: any Reminding
    let subject: ReminderSubject
    /// The entry of the history that the new reminder takes the place of.
    let replacing: Reminder.ID?
    /// Runs before the sheet for a custom time opens.
    let willCustomize: () -> Void

    public init(
        reminders: any Reminding, subject: ReminderSubject, replacing: Reminder.ID? = nil, willCustomize: @escaping () -> Void = {}
    ) {
        self.reminders = reminders
        self.subject = subject
        self.replacing = replacing
        self.willCustomize = willCustomize
    }

    public var body: some View {
        ForEach(ReminderPreset.allCases, id: \.self) { preset in
            Button(preset.title) { Task { await reminders.set(subject, preset, replacing: replacing) } }
        }
        Divider()
        Button("Custom…") {
            willCustomize()
            reminders.customize(subject, replacing: replacing)
        }
    }
}

/// The rules a reminder of an event can have.
public struct RuleTimes: View {
    let time: EventTime
    let isOff: (ReminderRule) -> Bool
    let choose: (ReminderRule) -> Void
    /// For a rule of the person's own.
    let customize: () -> Void

    public init(
        time: EventTime, isOff: @escaping (ReminderRule) -> Bool, choose: @escaping (ReminderRule) -> Void, customize: @escaping () -> Void
    ) {
        self.time = time
        self.isOff = isOff
        self.choose = choose
        self.customize = customize
    }

    public var body: some View {
        ForEach(ReminderRule.offered(for: time), id: \.self) { rule in
            Button(rule.menuTitle(for: time)) { choose(rule) }.disabled(isOff(rule))
        }
        Divider()
        Button("Custom…", action: customize)
    }
}

/// Sets a reminder of an event at once. Times that are over are off.
public struct EventReminderTimes: View {
    let reminders: any EventReminding
    let event: ReminderSubject
    /// The reminder that the new one takes the place of.
    let replacing: Reminder.ID?
    /// Runs before the sheet for a rule of the person's own opens.
    let willCustomize: () -> Void

    public init(
        reminders: any EventReminding, event: ReminderSubject, replacing: Reminder.ID? = nil, willCustomize: @escaping () -> Void = {}
    ) {
        self.reminders = reminders
        self.event = event
        self.replacing = replacing
        self.willCustomize = willCustomize
    }

    public var body: some View {
        if let time = event.event?.time {
            RuleTimes(time: time, isOff: { reminders.date(of: $0, for: time) == nil }) { rule in
                Task { await reminders.add([rule], to: event, replacing: replacing) }
            } customize: {
                willCustomize()
                reminders.customizeRule(for: event, replacing: replacing)
            }
        }
    }
}

public struct ReminderMenuItems: View {
    let reminders: any Reminding
    let subject: ReminderSubject

    public init(reminders: any Reminding, subject: ReminderSubject) {
        self.reminders = reminders
        self.subject = subject
    }

    public var body: some View {
        ReminderTimes(reminders: reminders, subject: subject)
        if let reminder = reminders.upcoming(for: subject.id) {
            Divider()
            Button("Delete Reminder for \(reminderTime(reminder.dueAt))") { Task { await reminders.remove(reminder.id) } }
        }
    }
}

public struct RemindMenu: View {
    let reminders: any Reminding
    let subject: ReminderSubject

    public init(reminders: any Reminding, subject: ReminderSubject) {
        self.reminders = reminders
        self.subject = subject
    }

    public var body: some View {
        Menu {
            ReminderMenuItems(reminders: reminders, subject: subject)
        } label: {
            Label("Remind Me", systemImage: "alarm")
        }
    }
}

/// Marks what has a reminder that is to come, or that went off and is unread.
public struct ReminderMark: View {
    let reminders: any Reminding
    let id: ReminderSubject.ID

    public init(reminders: any Reminding, id: ReminderSubject.ID) {
        self.reminders = reminders
        self.id = id
    }

    public var body: some View {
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
public struct ReminderStatusLine: View {
    let reminders: any Reminding
    let id: ReminderSubject.ID

    public init(reminders: any Reminding, id: ReminderSubject.ID) {
        self.reminders = reminders
        self.id = id
    }

    public var body: some View {
        if let status = reminderStatus(of: id, in: reminders) {
            HStack(spacing: 6) {
                ReminderMark(reminders: reminders, id: id)
                Text(status).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(status)
        }
    }
}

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

extension Reminder {
    /// In place of the time of one that has stopped.
    public static let notInCalendar = "Not in Calendar any more"

    /// What the name leaves open: "Repository of your-org", "10 minutes before", "1 month after 14 January".
    public func detail(in calendar: Calendar) -> String {
        switch subject.kind {
        case .repository: return "Repository of \(subject.owner)"
        case .pullRequest, .jira: return oneLine(subject.title ?? "")
        case .note: return "Note"
        case .news(let item): return item.source
        case .event(let event):
            let calendar = Calendar.gregorian(like: calendar), text = EventText(today: Day(dueAt, in: calendar), calendar: calendar)
            guard let rule, !isOffRule else { return "On \(text.start(of: event.time))" }
            let title = rule.title(for: event.time)
            return rule.side == .after && rule.unit >= .days ? "\(title) \(text.date(event.time.days(in: calendar).upperBound))" : title
        }
    }
}

/// Nil without a reminder that is to come or unread.
@MainActor public func reminderStatus(of id: ReminderSubject.ID, in reminders: any Reminding) -> String? {
    if let unread = reminders.unread(for: id) { return "Reminder went off: \(reminderTime(unread.dueAt))" }
    return reminders.upcoming(for: id).map { "Reminder: \(reminderTime($0.dueAt))" }
}

/// "Today at 15:30", "Tomorrow at 9:00", "12 Dec 2026 at 9:00".
public func reminderTime(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.doesRelativeDateFormatting = true
    // Not the time of the formatter: in many countries, that is "09:00" where the rest of Tug has "9:00".
    return "\(formatter.string(from: date)) at \(clockTime(date))"
}
