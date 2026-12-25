import Foundation

/// The PR, repository, note, news item or work item a reminder is about.
public struct ReminderSubject: Codable, Hashable, Identifiable, Sendable {
    /// Which of the five it is. A `switch` over it makes the compiler find every place that must know each kind.
    public enum Kind: Equatable, Sendable { case repository, pullRequest, note(UUID), news(News), jira(Jira) }

    /// What a reminder keeps of a news item, which may have left its feed by the time the reminder goes off.
    public struct News: Codable, Hashable, Sendable {
        public var feed: URL
        public var item: String
        /// The name of the source.
        public var source: String

        public var id: NewsItem.ID { NewsItem.ID(feed: feed, item: item) }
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
    /// The title of the PR, the note, the news item or the work item when the reminder was set; nil for a repository.
    public var title: String?
    /// The page on GitHub or in Jira, or the page of a news item; nil for a note.
    public var url: URL?
    /// The note, for a reminder about one.
    public var note: UUID?
    /// The news item, for a reminder about one.
    public var news: News?
    /// The work item, for a reminder about one.
    public var jira: Jira?

    public var kind: Kind {
        if let note { return .note(note) }
        if let news { return .news(news) }
        if let jira { return .jira(jira) }
        return number == nil ? .repository : .pullRequest
    }

    public var id: String {
        switch kind {
        case .repository, .pullRequest: number.map { "\(owner)/\(repo)#\($0)" } ?? "\(owner)/\(repo)"
        case .note(let note): Self.id(ofNote: note)
        case .news(let news): Self.id(ofNews: news.id)
        case .jira(let item): Self.id(of: item)
        }
    }

    /// What the person looks for: "app-ios #1831", "app-ios", "TEAM-431", or the title of a note or a news item.
    public var name: String {
        switch kind {
        case .repository, .pullRequest: number.map { "\(repo) #\($0)" } ?? repo
        case .note: title ?? "New Note"
        case .news(let news): title ?? news.source
        case .jira(let item): item.key
        }
    }

    /// "note:<UUID>". GitHub names can't hold a colon, so it never matches a PR or a repository.
    public static func id(ofNote noteID: UUID) -> ID { "note:\(noteID.uuidString)" }

    /// "news:<address of the feed> <ID of the item>". It never matches anything else either.
    public static func id(ofNews id: NewsItem.ID) -> ID { "news:\(id.feed.absoluteString) \(id.item)" }

    /// "jira:<site>/<key>". It never matches anything else either.
    public static func id(ofJira item: Tracker.WorkItem) -> ID { id(of: Jira(item)) }
    private static func id(of item: Jira) -> ID { "jira:\(item.site)/\(item.key)" }

    public init(_ note: Note) {
        owner = ""
        repo = ""
        title = note.title
        self.note = note.id
    }

    public init(_ item: NewsItem) {
        owner = ""
        repo = ""
        title = item.title
        url = item.page
        news = News(feed: item.id.feed, item: item.id.item, source: item.source)
    }

    public init(_ item: Tracker.WorkItem) {
        owner = ""
        repo = ""
        title = item.summary
        url = item.url
        jira = Jira(item)
    }

    public init(_ pr: PullRequest) {
        owner = pr.owner
        repo = pr.repo
        number = pr.number
        title = pr.title
        url = pr.url
    }

    public init(_ repository: Repository, owner: String) {
        self.owner = owner
        repo = repository.name
        url = repository.url
    }
}

extension ReminderSubject.Jira {
    public init(_ item: Tracker.WorkItem) { self.init(site: item.url.host() ?? "", key: item.key.description) }
}

/// A reminder that waits for its time, or that went off and is part of the history.
public struct Reminder: Codable, Hashable, Identifiable, Sendable {
    public var subject: ReminderSubject
    public var dueAt: Date
    /// Whether the person has seen it since it went off.
    public var isRead: Bool

    /// Differs for each time of the same PR, because the history can have several.
    public var id: String { "\(subject.id)@\(Int(dueAt.timeIntervalSince1970))" }

    public init(subject: ReminderSubject, dueAt: Date, isRead: Bool = false) {
        self.subject = subject
        self.dueAt = dueAt
        self.isRead = isRead
    }

    /// The first version saved reminders without `isRead`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        subject = try container.decode(ReminderSubject.self, forKey: .subject)
        dueAt = try container.decode(Date.self, forKey: .dueAt)
        isRead = try container.decodeIfPresent(Bool.self, forKey: .isRead) ?? false
    }

    public func isDue(at now: Date) -> Bool { dueAt <= now }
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
