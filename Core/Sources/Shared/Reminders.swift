import Foundation

/// The PR, repository, note, news item, work item or event a reminder is about.
public struct ReminderSubject: Codable, Hashable, Identifiable, Sendable {
    /// Which of the six it is. A `switch` over it makes the compiler find every place that must know each kind.
    public enum Kind: Equatable, Sendable { case repository, pullRequest, note(UUID), news(News), jira(Jira), event(Event) }

    /// What a reminder keeps of a news item, which may have left its feed by the time the reminder goes off.
    public struct News: Codable, Hashable, Sendable {
        public var feed: URL
        public var item: String
        /// The name of the source.
        public var source: String

        public init(feed: URL, item: String, source: String) {
            self.feed = feed
            self.item = item
            self.source = source
        }
    }

    /// A work item in Jira. Another site can have the same key.
    public struct Jira: Codable, Hashable, Sendable {
        /// "mysite.atlassian.net"
        public var site: String
        /// "TEAM-431"
        public var key: String

        public init(site: String, key: String) {
            self.site = site.lowercased()
            self.key = key
        }
    }

    /// Only a PR and a repository have one, and a `repo`. Else both are empty.
    public var owner: String
    public var repo: String
    /// Only a PR has one.
    public var number: Int?
    /// The title of the PR, the note, the news item, the work item or the event when the reminder was set; nil for a repository. When a note or an
    /// event gets another one, the reminder does too.
    public var title: String?
    /// The page on GitHub or in Jira, or the page of a news item; nil for a note and an event.
    public var url: URL?
    /// The note, for a reminder about one.
    public var note: UUID?
    /// The news item, for a reminder about one.
    public var news: News?
    /// The work item, for a reminder about one.
    public var jira: Jira?
    /// The event, for a reminder about one.
    public var event: Event?

    public var kind: Kind {
        if let note { return .note(note) }
        if let news { return .news(news) }
        if let jira { return .jira(jira) }
        if let event { return .event(event) }
        return number == nil ? .repository : .pullRequest
    }

    /// Whether this Tug knows what it is about. A newer one can have more kinds, and they would look like a repository without a name.
    fileprivate var isKnown: Bool {
        switch kind {
        case .repository, .pullRequest: !repo.isEmpty
        case .event(let event): event.own != nil || event.mac != nil
        case .note, .news, .jira: true
        }
    }

    public var id: String {
        switch kind {
        case .repository, .pullRequest: number.map { "\(owner)/\(repo)#\($0)" } ?? "\(owner)/\(repo)"
        case .note(let note): Self.id(ofNote: note)
        case .news(let news): Self.id(ofNews: news.item, in: news.feed)
        case .jira(let item): Self.id(ofJira: item)
        case .event(let event): event.own.map(Self.id(ofEvent:)) ?? event.mac.map(Self.id(ofEvent:)) ?? "event:"
        }
    }

    /// What the person looks for: "app-ios #1831", "app-ios", "TEAM-431", or the title of a note, a news item or an event.
    public var name: String {
        switch kind {
        case .repository, .pullRequest: number.map { "\(repo) #\($0)" } ?? repo
        case .note: title ?? "New Note"
        case .news(let news): title ?? news.source
        case .jira(let item): item.key
        case .event: title ?? "New Event"
        }
    }

    /// A note shows the title that it has now. The reminder gets that one only when the note is saved.
    public func name(noteTitle: (UUID) -> String?) -> String {
        if case .note(let id) = kind, let title = noteTitle(id) { return title }
        return name
    }

    /// "note:<UUID>". GitHub names can't hold a colon, so it never matches a PR or a repository.
    public static func id(ofNote noteID: UUID) -> ID { "note:\(noteID.uuidString)" }

    /// "news:<address of the feed> <ID of the item>". It never matches anything else either.
    public static func id(ofNews item: String, in feed: URL) -> ID { "news:\(feed.absoluteString) \(item)" }

    /// "jira:<site>/<key>". It never matches anything else either.
    public static func id(ofJira item: Jira) -> ID { "jira:\(item.site)/\(item.key)" }

    /// A PR, or a repository when there is no number.
    public init(owner: String, repo: String, number: Int? = nil, title: String? = nil, url: URL?) {
        self.owner = owner
        self.repo = repo
        self.number = number
        self.title = title
        self.url = url
    }

    public init(note: UUID, title: String) {
        self.init(owner: "", repo: "", title: title, url: nil)
        self.note = note
    }

    public init(news: News, title: String, url: URL) {
        self.init(owner: "", repo: "", title: title, url: url)
        self.news = news
    }

    public init(jira: Jira, title: String, url: URL) {
        self.init(owner: "", repo: "", title: title, url: url)
        self.jira = jira
    }
}

/// A reminder that waits for its time, or that went off and is part of the history.
public struct Reminder: Codable, Hashable, Identifiable, Sendable {
    public var subject: ReminderSubject
    public var dueAt: Date
    /// Whether the person has seen it since it went off.
    public var isRead: Bool
    /// Only a reminder of an event has one: when it comes, seen from the event.
    public var rule: ReminderRule?
    /// Whether it comes at another time than its rule says: it was put off, or the event moved so close that it came at once.
    public var isOffRule: Bool
    /// Since when its event is missing. It doesn't come then.
    public var stoppedAt: Date?

    /// Differs for each time of the same PR, because the history can have several. An event can also have several to come.
    public var id: String { "\(subject.id)@\(Int(dueAt.timeIntervalSince1970))" }

    public init(
        subject: ReminderSubject, dueAt: Date, isRead: Bool = false, rule: ReminderRule? = nil, isOffRule: Bool = false, stoppedAt: Date? = nil
    ) {
        self.subject = subject
        self.dueAt = dueAt
        self.isRead = isRead
        self.rule = rule
        self.isOffRule = isOffRule
        self.stoppedAt = stoppedAt
    }

    private enum CodingKeys: String, CodingKey { case subject, dueAt, isRead, rule, isOffRule, stoppedAt }

    /// The first version saved reminders without `isRead`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        subject = try container.decode(ReminderSubject.self, forKey: .subject)
        guard subject.isKnown else {
            throw DecodingError.dataCorruptedError(forKey: .subject, in: container, debugDescription: "This Tug doesn't know what it is about.")
        }
        dueAt = try container.decode(Date.self, forKey: .dueAt)
        isRead = try container.decodeIfPresent(Bool.self, forKey: .isRead) ?? false
        rule = try container.decodeIfPresent(ReminderRule.self, forKey: .rule)
        isOffRule = try container.decodeIfPresent(Bool.self, forKey: .isOffRule) ?? false
        stoppedAt = try container.decodeIfPresent(Date.self, forKey: .stoppedAt)
    }

    /// What only events have is in the file only when it says something.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(subject, forKey: .subject)
        try container.encode(dueAt, forKey: .dueAt)
        try container.encode(isRead, forKey: .isRead)
        try container.encodeIfPresent(rule, forKey: .rule)
        if isOffRule { try container.encode(true, forKey: .isOffRule) }
        try container.encodeIfPresent(stoppedAt, forKey: .stoppedAt)
    }

    /// Never while it has stopped.
    public func isDue(at now: Date) -> Bool { stoppedAt == nil && dueAt <= now }

    /// When the person has changed its event in the sheet, which says when each reminder comes, or that its time is over. One that has passed since
    /// the sheet opened is unread: they may have missed that.
    public func saved(with event: ReminderSubject, openedAt: Date, in calendar: Calendar) -> Reminder {
        var new = self
        new.subject = event
        guard let rule, let time = event.event?.time, time != subject.event?.time else { return new }
        new.dueAt = rule.date(for: time, in: calendar)
        (new.isRead, new.isOffRule, new.stoppedAt) = (new.dueAt <= openedAt, false, nil)
        return new
    }
}

/// The times the menu offers.
public enum ReminderPreset: CaseIterable, Sendable {
    case in30Minutes, in1Hour, in3Hours, tomorrowMorning, in3Days

    public func date(from now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .in30Minutes: return ReminderUnit.minutes.date(30, from: now, calendar: calendar)
        case .in1Hour: return ReminderUnit.hours.date(1, from: now, calendar: calendar)
        case .in3Hours: return ReminderUnit.hours.date(3, from: now, calendar: calendar)
        case .in3Days: return ReminderUnit.days.date(3, from: now, calendar: calendar)
        case .tomorrowMorning:
            let tomorrow = ReminderUnit.days.date(1, from: calendar.startOfDay(for: now), calendar: calendar)
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }
    }
}

/// The units of a time the person types.
public enum ReminderUnit: CaseIterable, Sendable {
    case minutes, hours, days

    /// Days keep the time on the clock, also when the clocks change. Hours and minutes are exact.
    public func date(_ amount: Int, from now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .minutes: now.addingTimeInterval(Double(amount) * 60)
        case .hours: now.addingTimeInterval(Double(amount) * 3600)
        case .days: calendar.date(byAdding: .day, value: amount, to: now) ?? now.addingTimeInterval(Double(amount) * 86_400)
        }
    }
}
