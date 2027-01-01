import Foundation

/// What the person chose in the window. It is in `calendar.json` and not with the events, so that a problem with it never takes them along.
struct CalendarChoices: Codable, Equatable {
    struct Hidden: Codable, Equatable {
        /// Of the one that the person hid. It stays, as the new ones are only a guess.
        var id: String
        /// What it was called last.
        var name: String
        var account: String
        /// The Mac can give a calendar another ID. These are the IDs of those that can be it, until it is back.
        var newIDs: [String]?
        /// The IDs of those that were there next to it. So none of them can be it.
        var others: [String]?
    }

    var hidden: [Hidden] = []
    /// Those that are only in Tug.
    var hidesOwn = false
    /// Those of Tug, also about other things than events.
    var showsReminders = true

    init() {}

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hidden = try container.decode([Hidden].self, forKey: .hidden)
        hidesOwn = try container.decode(Bool.self, forKey: .hidesOwn)
        // The first version had no reminders.
        showsReminders = try container.decodeIfPresent(Bool.self, forKey: .showsReminders) ?? true
    }

    func hides(_ calendar: MacCalendarInfo) -> Bool { hidden.contains { $0.means(calendar) } }

    /// Only this one changes. Of two that can be a hidden one, the other one stays hidden. `calendars`: all that are there now.
    mutating func hide(_ isHidden: Bool, _ calendar: MacCalendarInfo, among calendars: [MacCalendarInfo]) {
        let rest = calendars.filter { $0.id != calendar.id && hides($0) }
        hidden.removeAll { $0.means(calendar) }
        let new = rest.filter { !hides($0) } + (isHidden ? [calendar] : [])
        hidden += new.map { Hidden($0, among: calendars) }
    }

    /// After each reading. A calendar can get another ID, and later another name: this notes the one while the other still finds it.
    mutating func follow(_ calendars: [MacCalendarInfo]) {
        for index in hidden.indices { hidden[index].follow(calendars) }
    }
}

extension CalendarChoices.Hidden {
    fileprivate init(_ calendar: MacCalendarInfo, among calendars: [MacCalendarInfo], others: [String]? = nil) {
        let others = Self.adding(calendars.filter { $0.id != calendar.id }, to: others)
        self.init(id: calendar.id, name: calendar.name, account: calendar.account, others: others)
    }

    fileprivate func means(_ calendar: MacCalendarInfo) -> Bool {
        if id == calendar.id { return true }
        if others?.contains(calendar.id) == true { return false }
        return (name, account) == (calendar.name, calendar.account) || newIDs?.contains(calendar.id) == true
    }

    fileprivate mutating func follow(_ calendars: [MacCalendarInfo]) {
        if let same = calendars.first(where: { $0.id == id }) { return self = Self(same, among: calendars, others: others) }
        let found = calendars.filter(means)
        newIDs = Self.adding(found, to: newIDs)
        // With two of them, nobody can say which name is its own.
        if found.count == 1 { (name, account) = (found[0].name, found[0].account) }
    }

    /// The files from before have no such list.
    private static func adding(_ calendars: [MacCalendarInfo], to ids: [String]?) -> [String] {
        (ids ?? []) + calendars.map(\.id).filter { ids?.contains($0) != true }
    }
}
