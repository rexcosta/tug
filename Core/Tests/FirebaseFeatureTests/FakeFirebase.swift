import Foundation
@testable import FirebaseFeature

/// Answers in place of `firebase`, and records what it was asked. Without other orders, an app has one event in each hour.
final class FakeFirebase: Firebase.AccountClient, Firebase.ProjectsClient, Firebase.AppsClient, Firebase.CrashlyticsClient, @unchecked Sendable {
    struct ReportCall: Hashable, Sendable {
        var name: Firebase.CrashReport.Name
        var app: Firebase.AppID
        var issue: String?
        var start: Date?
        var end: Date?
        var kinds: [Firebase.CrashIssue.Kind]
        var limit: Int
    }

    private let lock = NSLock()
    private var recorded: [String] = []
    private var recordedReports: [ReportCall] = []
    private var running = 0
    private var mostRunning = 0

    var isInstalled = true
    var email: String? = "me@example.com"
    var projects = [Firebase.Project(id: "harbor", number: "1", name: "Harbor", defaultSite: nil), Firebase.Project(id: "lumen", number: "2", name: nil, defaultSite: nil)]
    var apps: [Firebase.Project.ID: [Firebase.App]] = [
        "harbor": [Firebase.App(id: .android, name: "Harbor", bundleID: "com.example.harbor"), Firebase.App(id: .iOS, name: "Harbor", bundleID: "com.example.harbor")],
        "lumen": [Firebase.App(id: .web, name: nil, bundleID: nil)],
    ]
    /// By the name of a call, such as "projects" or "topIssues".
    var failures: [String: Firebase.Error] = [:]
    /// Why a single report can't be read.
    var failsReport: @Sendable (ReportCall) -> Firebase.Error? = { _ in nil }
    /// Those that a report should have in place of the usual ones.
    var rows: @Sendable (ReportCall) -> [Firebase.CrashReport.Row]? = { _ in nil }
    var totalRows: Int?
    var crashEvents: [Firebase.CrashEvent] = []
    /// Runs before each answer, so that a test can hold it. The second one has more about a report.
    var beforeAnswer: @Sendable (String) async -> Void = { _ in }
    var beforeReport: @Sendable (ReportCall) async -> Void = { _ in }

    /// As when the command is done at the moment that it is cancelled.
    var answersWhenCancelled = false

    /// Every call, such as "apps harbor" and "topIssues".
    var calls: [String] { lock.withLock { recorded } }
    var reports: [ReportCall] { lock.withLock { recordedReports } }
    var mostAtOnce: Int { lock.withLock { mostRunning } }
    func forgetCalls() { lock.withLock { (recorded, recordedReports) = ([], []) } }

    private func answer<Value>(_ call: String, of report: ReportCall? = nil, _ value: () -> Value) async throws(Firebase.Error) -> Value {
        lock.withLock {
            recorded.append(call)
            if let report { recordedReports.append(report) }
            running += 1
            mostRunning = max(mostRunning, running)
        }
        defer { lock.withLock { running -= 1 } }
        let value = value()
        await beforeAnswer(call)
        if let report { await beforeReport(report) }
        // Like the real one, which stops its command.
        if Task.isCancelled, !answersWhenCancelled { throw .cancelled }
        if let failure = failures[String(call.prefix { $0 != " " })] ?? report.flatMap(failsReport) { throw failure }
        return value
    }

    // MARK: Account

    func isAuthenticated() async throws(Firebase.Error) -> Bool { try await currentAccount() != nil }
    func currentAccount() async throws(Firebase.Error) -> String? { try await answer("account") { email } }
    func startLogIn() async throws(Firebase.Error) -> Firebase.LoginSession {
        try await answer("login") { Firebase.LoginSession(id: "5D3AB", url: URL(string: "https://auth.example.com/login")!) }
    }
    func finishLogIn(code: String) async throws(Firebase.Error) { try await answer("code \(code)") {} }
    func logOut() async throws(Firebase.Error) { try await answer("logout") {} }

    // MARK: Projects and apps

    func list() async throws(Firebase.Error) -> [Firebase.Project] { try await answer("projects") { projects } }
    func list(in project: Firebase.Project.ID, platform: Firebase.Platform?) async throws(Firebase.Error) -> [Firebase.App] {
        try await answer("apps \(project)") { apps[project] ?? [] }
    }
    func sdkConfig(for app: Firebase.AppID) async throws(Firebase.Error) -> Firebase.SDKConfig { throw .notSupported("sdkConfig") }

    // MARK: Crashlytics

    func report(
        _ name: Firebase.CrashReport.Name, for app: Firebase.AppID, issue: Firebase.CrashIssue.ID?, filter: Firebase.CrashFilter, limit: Int
    ) async throws(Firebase.Error) -> Firebase.CrashReport {
        let call = ReportCall(name: name, app: app, issue: issue, start: filter.start, end: filter.end, kinds: filter.kinds, limit: limit)
        return try await answer(name.description, of: call) {
            Firebase.CrashReport(name: name, rows: rows(call) ?? Self.usualRows(call), totalRows: totalRows)
        }
    }

    /// The crash-free numbers are only right when the report was asked about crashes.
    private static func usualRows(_ call: ReportCall) -> [Firebase.CrashReport.Row] {
        let hours = Int((call.end ?? .now).timeIntervalSince(call.start ?? .now) / 3600)
        let isRight = call.kinds == [.crash]
        switch call.name {
        case .appSummary where call.app.platform == .web: return [row(nil, events: hours, users: 2)]
        case .appSummary: return [row(nil, events: hours, users: 2, crashFree: isRight ? 99.5 : 1)]
        case .topIssues: return [row(.issue(crashIssue("a1")), events: hours, users: 2)]
        case .releaseVersions: return [row(.version(version("2.0 (20)")), events: hours, users: 2, crashFree: isRight ? 99.5 : 1)]
        case .topVersions: return [row(.version(version("2.0 (20)")), events: hours, users: 2)]
        default: return []
        }
    }

    func events(
        ofIssue issue: Firebase.CrashIssue.ID, variant: Firebase.CrashIssue.Variant.ID?, for app: Firebase.AppID, filter: Firebase.CrashFilter, limit: Int
    ) async throws(Firebase.Error) -> [Firebase.CrashEvent] {
        let call = ReportCall(name: "events", app: app, issue: issue, start: filter.start, end: filter.end, kinds: filter.kinds, limit: limit)
        return try await answer("events", of: call) { crashEvents }
    }

    // Tug doesn't use these.
    func reports(for app: Firebase.AppID) async throws(Firebase.Error) -> [Firebase.CrashReport.Info] { throw .notSupported("reports") }
    func issue(_ issue: Firebase.CrashIssue.ID, for app: Firebase.AppID) async throws(Firebase.Error) -> Firebase.CrashIssue { throw .notSupported("issue") }
    func setState(_ state: Firebase.CrashIssue.State, ofIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID) async throws(Firebase.Error) {
        throw .notSupported("setState")
    }
    func events(_ events: [Firebase.CrashEvent.ID], for app: Firebase.AppID) async throws(Firebase.Error) -> [Firebase.CrashEvent] { throw .notSupported("events") }
    func notes(onIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID, limit: Int) async throws(Firebase.Error) -> [Firebase.CrashNote] {
        throw .notSupported("notes")
    }
    func addNote(_ text: String, toIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID) async throws(Firebase.Error) -> Firebase.CrashNote {
        throw .notSupported("addNote")
    }
    func deleteNote(_ note: Firebase.CrashNote.ID, fromIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID) async throws(Firebase.Error) {
        throw .notSupported("deleteNote")
    }
    func uploadSymbols(_ dSYMs: [URL], for app: Firebase.AppID, platform: Firebase.ApplePlatform, tool: URL) async throws(Firebase.Error) {
        throw .notSupported("uploadSymbols")
    }
}

extension Firebase.AppID {
    static let iOS: Self = "1:1:ios:a1"
    static let android: Self = "1:1:android:b2"
    static let web: Self = "1:2:web:c3"
}

func crashIssue(_ id: String, _ kind: Firebase.CrashIssue.Kind? = .crash) -> Firebase.CrashIssue {
    Firebase.CrashIssue(
        id: id, title: "\(id).swift", subtitle: "main()", kind: kind, state: .open, signals: [], firstVersion: "1.0 (1)", lastVersion: "2.0 (20)",
        firstSeenAt: nil, lastSeenAt: nil, sampleEvent: nil, variants: [], url: URL(string: "https://console.example.com/\(id)")
    )
}

func version(_ name: String) -> Firebase.AppVersion { Firebase.AppVersion(displayName: name, version: nil, build: nil) }
func system(_ name: String?, _ version: String?, type: String? = nil) -> Firebase.OperatingSystem {
    Firebase.OperatingSystem(displayName: name.map { "\($0) (\(version ?? ""))" }, name: name, version: version, deviceType: type)
}
func device(_ name: String, _ marketingName: String? = nil) -> Firebase.Device { Firebase.Device(displayName: name, marketingName: marketingName, browser: nil) }

/// `events` nil: a row that has counts only in its finer rows.
func row(
    _ subject: Firebase.CrashReport.Subject?, events: Int?, users: Int = 1, crashFree: Double? = nil, _ finer: [Firebase.CrashReport.Row] = []
) -> Firebase.CrashReport.Row {
    let counts = events.map {
        Firebase.CrashReport.Counts(
            events: $0, affectedUsers: users, affectedSessions: nil, totalUsers: nil, totalSessions: nil, crashFreeUsers: crashFree, crashFreeSessions: crashFree
        )
    }
    return Firebase.CrashReport.Row(subject: subject, counts: counts, rows: finer)
}
