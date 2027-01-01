import Foundation
import Shared

/// An event that is only in Tug, while the person writes it.
struct EventDraft: Identifiable, Equatable {
    struct NewReminder: Identifiable, Equatable {
        let id = UUID()
        var rule: RuleDraft
        /// Whether the person writes the rule. Else it is one of the menu.
        let isCustom: Bool
    }

    /// A reminder, as it is once the event is saved.
    struct ReminderRow: Identifiable, Equatable {
        enum ID: Hashable { case saved(Reminder.ID), new(UUID) }

        let id: ID
        let title: String
        let date: Date
        let isOver: Bool
    }

    let id: UUID
    let isNew: Bool
    /// When the sheet opened.
    let openedAt: Date
    var title: String
    var notes: String
    var added: [NewReminder] = []
    /// The reminders that the person deleted.
    private(set) var gone: Set<Reminder.ID> = []
    /// The days and the times are apart. So the times are there again when the person switches back.
    var isAllDay: Bool { didSet { if isAllDay != oldValue { takeOver() } } }

    private var firstDay: Day, lastDay: Day
    private var startTime: Date, endTime: Date
    private let calendar: Calendar

    /// An hour on this day: from the next full hour on when it is today, and else at 10:00.
    init(on day: Day, now: Date, in calendar: Calendar) {
        let hour = calendar.nextDate(after: now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? now
        let start = if day != Day(now, in: calendar) {
            day.at(10, in: calendar)
        } else {
            // In the last hour of a day, the next one is tomorrow.
            Day(hour, in: calendar) == day ? hour : hour.addingTimeInterval(-3600)
        }
        (id, isNew, openedAt, title, notes, isAllDay) = (UUID(), true, now, "", "", false)
        (firstDay, lastDay, startTime, endTime, self.calendar) = (day, day, start, start.addingTimeInterval(3600), calendar)
    }

    init(_ event: OwnEvent, now: Date, in calendar: Calendar) {
        let days = event.time.days(in: calendar)
        (id, isNew, openedAt, title, notes) = (event.id, false, now, event.title, event.notes)
        (firstDay, lastDay, self.calendar) = (days.lowerBound, days.upperBound, calendar)
        switch event.time {
        // Times to start with, in case it gets some.
        case .days: (isAllDay, startTime, endTime) = (true, days.lowerBound.at(10, in: calendar), days.upperBound.at(11, in: calendar))
        case .moments(let start, let end): (isAllDay, startTime, endTime) = (false, start, end)
        }
    }

    /// Why it can't be saved like that, or nil.
    var problem: String? {
        // macOS takes "28" for the year 28. And in the file, a year has four digits.
        if [start, end].contains(where: { !(1000...9999).contains(calendar.component(.year, from: $0)) }) { return "The year needs four digits." }
        if end < start { return "The end is before the start." }
        let amounts = RuleDraft.amounts
        return rules.count < added.count ? "A reminder needs a number from \(amounts.lowerBound) to \(amounts.upperBound)." : nil
    }

    var event: OwnEvent {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return OwnEvent(id: id, title: title.isEmpty ? CalendarEvent.noTitle : title, notes: notes, time: isAllDay ? .days(firstDay, through: lastDay) : times)
    }

    /// The end moves along. One before the start stays: the person typed it, and isn't done yet.
    var start: Date {
        get { isAllDay ? firstDay.start(in: calendar) : startTime }
        set {
            let moves = end >= start
            if isAllDay {
                let day = Day(newValue, in: calendar)
                if moves { lastDay = lastDay.adding(firstDay.days(until: day)) }
                firstDay = day
            } else {
                if moves { endTime += newValue.timeIntervalSince(startTime) }
                startTime = newValue
            }
        }
    }

    /// Between two keys it can be before the start, such as after the day and before the month. That is a problem, but it stays as it was typed.
    var end: Date {
        get { isAllDay ? lastDay.start(in: calendar) : endTime }
        set { if isAllDay { lastDay = Day(newValue, in: calendar) } else { endTime = newValue } }
    }

    // MARK: Reminders

    /// Of the new reminders.
    var rules: [ReminderRule] { added.compactMap(\.rule.rule) }

    /// All of the event but those that the person is writing, the earliest first. `saved` can have others too.
    func reminders(_ saved: [Reminder], now: Date) -> [ReminderRow] {
        let event = ReminderSubject(event)
        func row(_ id: ReminderRow.ID, _ rule: ReminderRule?, _ date: Date) -> ReminderRow {
            ReminderRow(id: id, title: event.event.flatMap { rule?.title(for: $0.time) } ?? "Reminder", date: date, isOver: date <= now)
        }
        let old = saved.filter { $0.subject.id == event.id && !gone.contains($0.id) }
            .map { row(.saved($0.id), $0.rule, $0.saved(with: event, openedAt: openedAt, in: calendar).dueAt) }
        let new = added.filter { !$0.isCustom }
            .compactMap { new in new.rule.rule.map { row(.new(new.id), $0, $0.date(for: self.event.time, in: calendar)) } }
        return (old + new).sorted { $0.date < $1.date }
    }

    mutating func add(_ rule: ReminderRule) { added.append(NewReminder(rule: RuleDraft(rule), isCustom: false)) }
    mutating func addCustom() { added.append(NewReminder(rule: .start, isCustom: true)) }

    mutating func delete(_ id: ReminderRow.ID) {
        switch id {
        case .saved(let id): gone.insert(id)
        case .new(let id): added.removeAll { $0.id == id }
        }
    }

    // MARK: Times

    private var times: EventTime { .moments(startTime, to: endTime) }

    /// The days take over what the times say, and the times move to the days that the person chose meanwhile.
    private mutating func takeOver() {
        let days = times.days(in: calendar)
        if isAllDay {
            (firstDay, lastDay) = (days.lowerBound, days.upperBound)
        } else {
            startTime = move(startTime, by: days.lowerBound.days(until: firstDay))
            endTime = max(startTime, move(endTime, by: days.upperBound.days(until: lastDay)))
        }
    }

    private func move(_ time: Date, by days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: time) ?? time }
}
