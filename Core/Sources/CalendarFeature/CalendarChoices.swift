import Foundation

/// What the person chose in the window. It is in `calendar.json` and not with the events, so that a problem with it never takes them along.
struct CalendarChoices: Codable, Equatable {
    struct Hidden: Codable, Equatable {
        var id: String
        var name: String
        var account: String
    }

    var hidden: [Hidden] = []
    /// Those that are only in Tug.
    var hidesOwn = false

    /// `calendars`: all that are there now.
    func hides(_ calendar: MacCalendarInfo, among calendars: [MacCalendarInfo]) -> Bool {
        hidden.contains { $0.means(calendar, among: calendars) }
    }

    mutating func hide(_ isHidden: Bool, _ calendar: MacCalendarInfo, among calendars: [MacCalendarInfo]) {
        hidden.removeAll { $0.means(calendar, among: calendars) }
        if isHidden { hidden.append(Hidden(id: calendar.id, name: calendar.name, account: calendar.account)) }
    }
}

extension CalendarChoices.Hidden {
    /// The Mac can give a calendar another ID. Then its name and its account count.
    fileprivate func means(_ calendar: MacCalendarInfo, among calendars: [MacCalendarInfo]) -> Bool {
        id == calendar.id || (name, account) == (calendar.name, calendar.account) && !calendars.contains { $0.id == id }
    }
}
