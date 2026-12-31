import Shared
import SwiftUI

/// Whether Tug may read the events of the Calendar app. macOS has no access that only reads.
enum CalendarAccess: Equatable, Sendable {
    /// `refused`: also when Tug may only add events. `restricted`: this Mac doesn't allow it, such as that of a company.
    case notAsked, refused, restricted, full
}

/// A calendar of the Calendar app.
struct MacCalendarInfo: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let account: String
    let color: Color

    init(id: String, name: String, account: String, color: Color) { (self.id, self.name, self.account, self.color) = (id, name, account, color) }

    /// What a reminder knows of it.
    init(_ home: ReminderSubject.Event.Mac.Home) { self.init(id: home.id, name: home.name, account: home.account, color: .gray) }

    /// By account, and then by name.
    func comesBefore(_ other: MacCalendarInfo) -> Bool {
        let order = account.localizedStandardCompare(other.account)
        return (order == .orderedSame ? name.localizedStandardCompare(other.name) : order) == .orderedAscending
    }
}

/// An event of the Calendar app, or one day of an event that repeats.
struct MacEvent: Hashable, Sendable {
    /// The one from the server. All days of a repeating event have the same, and another calendar can have it too.
    var id: String
    var calendar: MacCalendarInfo
    var title: String
    var time: EventTime
    /// The start that the series gave this day. It stays when only this day moves. Without a series, its start.
    var planned: Date
    var repeats: Bool
    var place: String?
    var notes: String
}

/// What the Calendar app has in some days.
struct MacReading: Sendable {
    var calendars: [MacCalendarInfo]
    var events: [MacEvent]
}

/// The Calendar app. Tug reads it, and never changes anything there.
protocol MacCalendar: Sendable {
    /// Looks only, and never asks.
    var access: CalendarAccess { get }
    /// macOS asks the person.
    func requestAccess() async
    /// Without events that are cancelled, or that the person declined. Nil without full access, also when it went away meanwhile.
    func read(_ range: Range<Date>) async -> MacReading?
    /// Asks the accounts for what is new, which then comes as a change.
    func sync() async
    /// Gives something when something changed. macOS doesn't say what. Many changes in a row can be one.
    func changes() -> AsyncStream<Void>
}
