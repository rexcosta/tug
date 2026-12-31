import Foundation
import Shared

/// An event that is only in Tug, while the person writes it.
struct EventDraft: Identifiable, Equatable {
    let id: UUID
    let isNew: Bool
    var title: String
    var notes: String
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
        (id, isNew, title, notes, isAllDay) = (UUID(), true, "", "", false)
        (firstDay, lastDay, startTime, endTime, self.calendar) = (day, day, start, start.addingTimeInterval(3600), calendar)
    }

    init(_ event: OwnEvent, in calendar: Calendar) {
        let days = event.time.days(in: calendar)
        (id, isNew, title, notes) = (event.id, false, event.title, event.notes)
        (firstDay, lastDay, self.calendar) = (days.lowerBound, days.upperBound, calendar)
        switch event.time {
        // Times to start with, in case it gets some.
        case .days: (isAllDay, startTime, endTime) = (true, days.lowerBound.at(10, in: calendar), days.upperBound.at(11, in: calendar))
        case .moments(let start, let end): (isAllDay, startTime, endTime) = (false, start, end)
        }
    }

    var event: OwnEvent {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return OwnEvent(id: id, title: title.isEmpty ? CalendarEvent.noTitle : title, notes: notes, time: isAllDay ? .days(firstDay, through: lastDay) : times)
    }

    /// The end moves along.
    var start: Date {
        get { isAllDay ? firstDay.start(in: calendar) : startTime }
        set {
            if isAllDay {
                let day = Day(newValue, in: calendar)
                (firstDay, lastDay) = (day, lastDay.adding(firstDay.days(until: day)))
            } else {
                (startTime, endTime) = (newValue, endTime.addingTimeInterval(newValue.timeIntervalSince(startTime)))
            }
        }
    }

    /// Never before the start.
    var end: Date {
        get { isAllDay ? lastDay.start(in: calendar) : endTime }
        set { if isAllDay { lastDay = max(firstDay, Day(newValue, in: calendar)) } else { endTime = max(startTime, newValue) } }
    }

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
