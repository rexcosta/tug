import Foundation
import Shared

extension ActionTarget {
    /// `calendar`: that of the Mac, because the prompt has the time there.
    static func event(_ event: CalendarEvent, in calendar: Calendar) -> ActionTarget {
        ActionTarget(kind: .event, folder: .events) { _ in
            var values: [Variable: String] = [
                .eventTitle: event.title, .eventTime: text(of: event.time, in: calendar), .eventNotes: String(event.notes.prefix(PromptText.limit)),
            ]
            values[.eventPlace] = event.place
            return values
        }
    }

    /// "2027-01-14 16:00 to 16:30". The same in each country, because Claude reads it.
    private static func text(of time: EventTime, in calendar: Calendar) -> String {
        switch time {
        case .days(let first, let last):
            return "\(first == last ? first.text : "\(first.text) to \(last.text)"), all day"
        case .moments(let start, let end):
            func clock(_ date: Date) -> String {
                String(format: "%02d:%02d", calendar.component(.hour, from: date), calendar.component(.minute, from: date))
            }
            let first = Day(start, in: calendar), last = Day(end, in: calendar), text = "\(first.text) \(clock(start))"
            if start == end { return text }
            return "\(text) to \(first == last ? clock(end) : "\(last.text) \(clock(end))")"
        }
    }
}
