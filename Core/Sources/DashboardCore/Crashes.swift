import Foundation

/// How far back the numbers of an app go. Firebase takes less than 90 days.
public enum CrashPeriod: String, CaseIterable, Identifiable, Sendable {
    case day, week, month, quarter

    public var id: Self { self }

    public var title: String {
        switch self {
        case .day: "Last 24 Hours"
        case .week: "Last 7 Days"
        case .month: "Last 30 Days"
        case .quarter: "Last 12 Weeks"
        }
    }

    /// The time of each bar in the chart, the oldest first. They touch, and Google leaves out the end of a time, so each event
    /// counts once. The last bar ends with the last full minute, so that every report of a page counts the same events. No bar is
    /// ever without time, as today is at midnight: `firebase` fails for that.
    public func bars(until now: Date, calendar: Calendar = .current) -> [DateInterval] {
        let end = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        let lastSecond = end.addingTimeInterval(-1)
        let starts: [Date]
        switch self {
        case .day:
            let hour = calendar.dateInterval(of: .hour, for: lastSecond)?.end ?? end
            starts = (1...8).reversed().map { hour.addingTimeInterval(Double(-3 * 3600 * $0)) }
        case .week: starts = Self.days(7, each: 1, until: lastSecond, calendar)
        case .month: starts = Self.days(30, each: 1, until: lastSecond, calendar)
        case .quarter: starts = Self.days(12, each: 7, until: lastSecond, calendar)
        }
        return zip(starts, starts.dropFirst() + [end]).map { DateInterval(start: $0, end: $1) }
    }

    /// The starts of `count` bars of whole days. The last one has the day of `last` in it.
    private static func days(_ count: Int, each length: Int, until last: Date, _ calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: last)
        return (0..<count).reversed().map { index in
            let day = calendar.date(byAdding: .day, value: 1 - (index + 1) * length, to: today) ?? today
            return calendar.startOfDay(for: day)
        }
    }
}

/// Which events the numbers count.
public enum CrashKind: String, CaseIterable, Identifiable, Sendable {
    case crashes, nonFatals, anrs, all

    public var id: Self { self }

    public var title: String {
        switch self {
        case .crashes: "Crashes"
        case .nonFatals: "Non-fatals"
        case .anrs: "ANRs"
        case .all: "All"
        }
    }

    /// Those that an app can have. Firebase doesn't tell the errors of a web app apart.
    public static func choices(for platform: Firebase.Platform) -> [CrashKind] {
        switch platform {
        case .apple: [.crashes, .nonFatals, .all]
        case .android: [.crashes, .nonFatals, .anrs, .all]
        case .web: [.all]
        }
    }
}

/// What the numbers count: which app, how far back, and which events.
public struct CrashQuery: Hashable, Sendable {
    public let app: Firebase.AppID
    public let period: CrashPeriod
    public let kind: CrashKind

    public init(app: Firebase.AppID, period: CrashPeriod, kind: CrashKind) {
        self.app = app
        self.period = period
        self.kind = kind
    }
}

public struct CrashSummary: Equatable, Sendable {
    public var events = 0
    public var affectedUsers = 0
    /// In percent, and about crashes, whatever the other numbers count. Nil for a web app, and when Firebase doesn't know how many
    /// people used the app.
    public var crashFreeUsers: Double?
    public var crashFreeSessions: Double?

    /// Nothing at all came from the app. One that people use has crash-free users, also when it never crashes.
    public var isSilent: Bool { events == 0 && crashFreeUsers == nil }
}

/// An issue, and how often it happened in the time that shows.
public struct CountedIssue: Identifiable, Hashable, Sendable {
    public let issue: Firebase.CrashIssue
    public let events: Int
    public let affectedUsers: Int

    public var id: Firebase.CrashIssue.ID { issue.id }
}

public struct CrashIssues: Equatable, Sendable {
    /// The one with the most events first.
    public let rows: [CountedIssue]
    /// How many there are. `firebase` gives 100 at most.
    public let total: Int
}

public struct CrashVersion: Identifiable, Equatable, Sendable {
    public let name: String
    public let events: Int
    /// In percent. Nil for a web app, and when Firebase doesn't know it.
    public let crashFreeUsers: Double?

    public var id: String { name }
}

/// What the events of an issue are split by. Web apps have browsers, and the others have devices.
public enum CrashSplit: Hashable, CaseIterable, Sendable { case versions, devices, systems }

/// How many events of an issue came from a version, a device or a system.
public struct CrashShare: Identifiable, Equatable, Sendable {
    public let name: String
    public let events: Int

    public var id: String { name }
}

/// One bar of the chart.
public struct CrashBar: Identifiable, Equatable, Sendable {
    public let time: DateInterval
    /// Nil until it is read.
    public internal(set) var events: Int?

    public var id: Date { time.start }
}

/// What Tug knows of an app for a `CrashQuery`. All of it counts the same time. The versions and the bars come after the rest, one
/// by one.
public struct CrashDashboard: Sendable {
    enum Part: Hashable, Sendable { case versions, bar(Int) }

    /// When Tug started to read it.
    public let readAt: Date
    public let summary: CrashSummary
    public let issues: CrashIssues
    public internal(set) var versions: [CrashVersion]?
    public internal(set) var bars: [CrashBar]
    /// Why some of the versions or bars couldn't be read.
    public internal(set) var problem: String?

    let id = UUID()
    /// How often the person had asked for new numbers.
    let round: Int
    /// What is still to be read. Its values from the time before, if any, show until then.
    var missing: Set<Part>

    public var time: DateInterval { DateInterval(start: bars[0].time.start, end: bars[bars.count - 1].time.end) }
}

/// What Tug knows of an issue, besides its row in the list. The parts come one by one.
public struct CrashDetails: Sendable {
    enum Part: Hashable, Sendable { case events, shares(CrashSplit) }

    /// The newest first.
    public internal(set) var events: [Firebase.CrashEvent]?
    public internal(set) var shares: [CrashSplit: [CrashShare]] = [:]
    /// Why some of it couldn't be read.
    public internal(set) var problem: String?

    /// The dashboard that the person came from. A newer one needs new details.
    let dashboard: UUID
    var missing: Set<Part> = Set([.events] + CrashSplit.allCases.map(Part.shares))
}

/// The numbers at the axis of a chart: whole ones, about four steps, and the last one isn't below the highest bar.
public func axisTicks(upTo most: Int) -> [Int] {
    let most = max(most, 1)
    let steps = sequence(first: 1) { $0 * 10 }.lazy.flatMap { [$0, 2 * $0, 5 * $0] }
    let step = steps.first { most <= 4 * $0 } ?? most
    return (0...(most + step - 1) / step).map { $0 * step }
}

/// "99.98%". Rounded down, so that an app with a crash never shows 100%.
public func crashFreeText(_ percent: Double, locale: Locale = .current) -> String {
    // As a decimal number: 99.99 / 100 as a `Double` is a little too small, and would show as 99.98%.
    let part = (Decimal(string: String(percent)) ?? Decimal(percent)) / 100
    return part.formatted(.percent.precision(.fractionLength(percent == 100 ? 0 : 2)).rounded(rule: .down).locale(locale))
}
