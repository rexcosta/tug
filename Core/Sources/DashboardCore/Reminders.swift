import Foundation

/// The PR, repository or note a reminder is about.
public struct ReminderSubject: Codable, Hashable, Identifiable, Sendable {
    /// Empty for a note, as is `repo`.
    public var owner: String
    public var repo: String
    /// Nil for a whole repository.
    public var number: Int?
    /// The title of the PR, or of the note when the reminder was set; nil for a repository.
    public var title: String?
    /// Nil for a note.
    public var url: URL?
    /// The note, for a reminder about one.
    public var note: UUID?

    public var id: String {
        if let note { return Self.id(ofNote: note) }
        return number.map { "\(owner)/\(repo)#\($0)" } ?? "\(owner)/\(repo)"
    }

    /// What the person looks for: "app-ios #1831", "app-ios", or the title of a note.
    public var name: String {
        if note != nil { return title ?? "New Note" }
        return number.map { "\(repo) #\($0)" } ?? repo
    }

    /// "note:<UUID>". GitHub names can't hold a colon, so it never matches a PR or a repository.
    public static func id(ofNote noteID: UUID) -> ID { "note:\(noteID.uuidString)" }

    public init(_ note: Note) {
        owner = ""
        repo = ""
        title = note.title
        self.note = note.id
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
