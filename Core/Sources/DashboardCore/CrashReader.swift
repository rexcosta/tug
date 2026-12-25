import Foundation

/// Asks Crashlytics for what the Firebase window shows. Each function runs `firebase` once, and `summary` up to twice.
struct CrashReader: Sendable {
    private static let mostVersions = 5
    private static let mostShares = 5
    private static let mostEvents = 10
    /// The most that `firebase` gives.
    private static let mostRows = 100

    private typealias Subject = Firebase.CrashReport.Subject
    private typealias Row = Firebase.CrashReport.Row

    let client: any Firebase.CrashlyticsClient

    // MARK: The whole app

    func summary(of query: CrashQuery, in time: DateInterval) async throws(Firebase.Error) -> CrashSummary {
        let kinds = query.kind.filter
        // Google takes every user with an event that the filter lets through off the crash-free ones. So only the filter for crashes
        // gives the right numbers.
        let hasOwnCrashes = query.app.platform == .web || kinds == [.crash]
        async let all = attempt { () async throws(Firebase.Error) in try await total(of: query.app, kinds, in: time) }
        let crashes = hasOwnCrashes ? nil : try await total(of: query.app, [.crash], in: time)
        let counts = try await all.get()
        let crashFree = hasOwnCrashes ? counts : crashes
        return CrashSummary(
            events: counts?.events ?? 0, affectedUsers: counts?.affectedUsers ?? 0, crashFreeUsers: crashFree?.crashFreeUsers,
            crashFreeSessions: crashFree?.crashFreeSessions
        )
    }

    /// For one bar of the chart.
    func events(of query: CrashQuery, in time: DateInterval) async throws(Firebase.Error) -> Int {
        try await total(of: query.app, query.kind.filter, in: time)?.events ?? 0
    }

    func issues(of query: CrashQuery, in time: DateInterval) async throws(Firebase.Error) -> CrashIssues {
        let report = try await report(.topIssues, of: query.app, query.kind.filter, in: time, limit: Self.mostRows)
        let rows = report.rows.compactMap { row -> CountedIssue? in
            guard case .issue(let issue)? = row.subject else { return nil }
            return CountedIssue(issue: issue, events: row.counts?.events ?? 0, affectedUsers: row.counts?.affectedUsers ?? 0)
        }
        return CrashIssues(
            rows: rows.sorted { ($0.events, $0.affectedUsers, $1.id) > ($1.events, $1.affectedUsers, $0.id) }, total: report.totalRows ?? rows.count
        )
    }

    /// The newest versions of the app. A web app has no report of those, so there it is the ones with the most events. For the
    /// crash-free users, they always count crashes.
    func versions(of app: Firebase.AppID, in time: DateInterval) async throws(Firebase.Error) -> [CrashVersion] {
        let name: Firebase.CrashReport.Name = app.platform == .web ? .topVersions : .releaseVersions
        return try await report(name, of: app, [.crash], in: time, limit: Self.mostVersions).rows.compactMap { row in
            guard case .version(let version)? = row.subject else { return nil }
            return CrashVersion(name: version.title, events: Self.events(of: row), crashFreeUsers: row.counts?.crashFreeUsers)
        }
    }

    // MARK: An issue

    /// The newest first.
    func latestEvents(
        of issue: Firebase.CrashIssue.ID, in app: Firebase.AppID, _ time: DateInterval
    ) async throws(Firebase.Error) -> [Firebase.CrashEvent] {
        let filter = Firebase.CrashFilter(start: time.start, end: time.end)
        return try await client.events(ofIssue: issue, variant: nil, for: app, filter: filter, limit: Self.mostEvents)
    }

    func shares(
        _ split: CrashSplit, of issue: Firebase.CrashIssue.ID, in app: Firebase.AppID, _ time: DateInterval
    ) async throws(Firebase.Error) -> [CrashShare] {
        let rows = try await report(split.report(for: app.platform), of: app, issue: issue, [], in: time, limit: Self.mostRows).rows
        var events: [String: Int] = [:]
        for row in split == .systems ? rows.flatMap(Self.finest) : rows {
            // Two models can have the same name for people, such as the iPhone of two regions.
            if let name = row.subject.flatMap(Self.title) { events[name, default: 0] += Self.events(of: row) }
        }
        let shares = events.map { CrashShare(name: $0, events: $1) }.sorted { ($0.events, $1.name) > ($1.events, $0.name) }
        return Array(shares.prefix(Self.mostShares))
    }

    // MARK: Reports

    private func total(
        of app: Firebase.AppID, _ kinds: [Firebase.CrashIssue.Kind], in time: DateInterval
    ) async throws(Firebase.Error) -> Firebase.CrashReport.Counts? {
        try await report(.appSummary, of: app, kinds, in: time, limit: 1).rows.first?.counts
    }

    private func report(
        _ name: Firebase.CrashReport.Name, of app: Firebase.AppID, issue: Firebase.CrashIssue.ID? = nil, _ kinds: [Firebase.CrashIssue.Kind],
        in time: DateInterval, limit: Int
    ) async throws(Firebase.Error) -> Firebase.CrashReport {
        // `firebase` refuses kinds for a web app.
        let filter = Firebase.CrashFilter(start: time.start, end: time.end, kinds: app.platform == .web ? [] : kinds)
        return try await client.report(name, for: app, issue: issue, filter: filter, limit: limit)
    }

    private static func title(of subject: Subject) -> String? {
        switch subject {
        case .version(let version): version.title
        case .device(let device): device.title
        case .operatingSystem(let system): system.title
        case .browser(let name): name.isEmpty ? unknown : name
        case .issue, .variant, .customKey, .other: nil
        }
    }

    /// The versions of the systems, when Google groups them by something else, such as the size of the device.
    private static func finest(_ row: Row) -> [Row] { row.rows.isEmpty ? [row] : row.rows.flatMap(finest) }

    /// A row can have its counts only in its finer rows.
    private static func events(of row: Row) -> Int { row.counts?.events ?? row.rows.reduce(0) { $0 + events(of: $1) } }
}

/// Keeps the type of the error, which `async let` loses.
func attempt<Value: Sendable>(_ work: @Sendable () async throws(Firebase.Error) -> Value) async -> Result<Value, Firebase.Error> {
    do throws(Firebase.Error) { return .success(try await work()) } catch { return .failure(error) }
}

private let unknown = "Unknown"

extension CrashKind {
    fileprivate var filter: [Firebase.CrashIssue.Kind] {
        switch self {
        case .crashes: [.crash]
        case .nonFatals: [.nonFatal]
        case .anrs: [.anr]
        case .all: []
        }
    }
}

extension CrashSplit {
    fileprivate func report(for platform: Firebase.Platform) -> Firebase.CrashReport.Name {
        switch self {
        case .versions: .topVersions
        case .systems: .topOperatingSystems
        case .devices:
            switch platform {
            case .apple: .topAppleDevices
            case .android: .topAndroidDevices
            case .web: .topBrowsers
            }
        }
    }
}

extension Firebase.AppVersion {
    /// "2.0 (20)".
    public var title: String { displayName ?? version ?? unknown }
}

extension Firebase.Device {
    /// "iPhone 16 Pro", or "Chrome (143)" for a web app.
    public var title: String { marketingName ?? browser ?? displayName ?? unknown }
}

extension Firebase.OperatingSystem {
    /// "iOS 19.2".
    public var title: String {
        if let name, let version { return "\(name) \(version)" }
        return displayName ?? name ?? deviceType?.capitalized ?? unknown
    }
}
