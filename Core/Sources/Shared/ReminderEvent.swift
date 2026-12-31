import Foundation

/// A day or a moment. In JSON one value, such as "2027-01-14".
public enum EventStart: Hashable, Sendable { case day(Day), moment(Date) }

extension EventStart: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = if let day = try? container.decode(Day.self) { .day(day) } else { .moment(try container.decode(Date.self)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .day(let day): try container.encode(day)
        case .moment(let date): try container.encode(date)
        }
    }

    /// The same everywhere, for an ID.
    var text: String {
        switch self {
        case .day(let day): day.text
        case .moment(let date): date.formatted(.iso8601)
        }
    }
}

extension ReminderSubject {
    /// An event, as Tug knew it last. It is either only in Tug, or from the Calendar app.
    public struct Event: Hashable, Sendable {
        /// What finds an event of the Calendar app again. What is missing here can't be added to reminders that are saved already.
        public struct Mac: Codable, Hashable, Sendable {
            /// The calendar that it is in. On another Mac, it has another ID.
            public struct Home: Codable, Hashable, Sendable {
                public var id: String, name: String, account: String

                public init(id: String, name: String, account: String) { (self.id, self.name, self.account) = (id, name, account) }
            }

            /// The one from the server. All days of a repeating event have the same.
            public var id: String
            /// The start that the series gave this day. It stays when only this day moves.
            public var planned: EventStart
            public var repeats: Bool
            public var calendar: Home
            /// Whether nothing else in its calendar has its ID or title on that day, and in that week.
            public var isOnlyOfDay: Bool, isOnlyOfWeek: Bool

            public init(id: String, planned: EventStart, repeats: Bool, calendar: Home, isOnlyOfDay: Bool, isOnlyOfWeek: Bool) {
                (self.id, self.planned, self.repeats, self.calendar) = (id, planned, repeats, calendar)
                (self.isOnlyOfDay, self.isOnlyOfWeek) = (isOnlyOfDay, isOnlyOfWeek)
            }
        }

        public var own: UUID?
        public var mac: Mac?
        public var time: EventTime

        public init(own: UUID, time: EventTime) { (self.own, self.time) = (own, time) }
        public init(mac: Mac, time: EventTime) { (self.mac, self.time) = (mac, time) }
    }

    public init(event: Event, title: String) {
        self.init(owner: "", repo: "", title: title, url: nil)
        self.event = event
    }

    /// "event:<UUID>". It never matches anything else.
    public static func id(ofEvent own: UUID) -> String { "event:\(own.uuidString)" }

    /// "event:<ID>", and for a day of a repeating event "event:<ID> 2027-01-14". The day is the one that the series gave it.
    public static func id(ofEvent mac: Event.Mac) -> String { "event:\(mac.id)\(mac.repeats ? " \(mac.planned.text)" : "")" }
}

/// In JSON, the keys of its time are next to its own.
extension ReminderSubject.Event: Codable {
    private enum CodingKeys: String, CodingKey { case own, mac }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        own = try container.decodeIfPresent(UUID.self, forKey: .own)
        mac = try container.decodeIfPresent(Mac.self, forKey: .mac)
        time = try EventTime(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(own, forKey: .own)
        try container.encodeIfPresent(mac, forKey: .mac)
        try time.encode(to: encoder)
    }
}
