import Foundation
import Observation

/// The Firebase projects of the person, and the crashes of the selected app. It reads only what the open window shows, and keeps
/// what it read in memory only. It changes nothing in Firebase, but the first read of a project can turn on an API there: so Tug
/// asks before.
@MainActor @Observable
public final class FirebaseStore {
    /// Why nothing can be read until the person sets up `firebase`. `outdated` names what is too old: "firebase 15.1.0".
    public enum SetupProblem: Equatable, Sendable { case missing, outdated(String), loggedOut }
    /// `waiting` is for the person, who gets a code from Google.
    public enum LoginState: Equatable, Sendable { case idle, starting, waiting(Firebase.LoginSession), finishing }

    /// What the person chose to see.
    public struct Trigger: Hashable, Sendable {
        fileprivate let project: Firebase.Project.ID?
        fileprivate let app: String?
        fileprivate let period: CrashPeriod
        fileprivate let kind: CrashKind
        fileprivate let issue: Firebase.CrashIssue.ID?
        fileprivate let isAllowed: Bool
        fileprivate let round: Int
    }

    private enum Key {
        static let project = "firebaseProject"
        static let apps = "firebaseApps"
        static let period = "firebasePeriod"
        static let kind = "firebaseKind"
        static let allowed = "firebaseAllowedProjects"
    }

    private struct List<Item> {
        let items: [Item]
        let readAt: Date
        let round: Int
    }

    /// Puts what was read into its page.
    private typealias Change<Page> = @Sendable (inout Page) -> Void

    private struct DetailsKey: Hashable {
        let query: CrashQuery
        let issue: Firebase.CrashIssue.ID
    }

    /// Each run is a process of about 140 MB, and Google limits those who ask for too much at once.
    private static let mostAtOnce = 4
    /// Older numbers are read again when they show.
    private static let timeUntilOld: TimeInterval = 5 * 60

    public private(set) var setupProblem: SetupProblem?
    public private(set) var loginState = LoginState.idle
    /// Why the last login failed.
    public private(set) var loginError: String?
    /// Why the projects couldn't be read. Those of the time before stay.
    public private(set) var projectsProblem: String?

    public var selectedProjectID: Firebase.Project.ID? {
        didSet {
            guard selectedProjectID != oldValue else { return }
            openIssue = nil
            defaults.set(selectedProjectID, forKey: Key.project)
        }
    }
    public var period: CrashPeriod {
        didSet { defaults.set(period.rawValue, forKey: Key.period) }
    }
    /// The issue whose page shows in place of the dashboard.
    public var openIssue: CountedIssue?

    private var chosenKind: CrashKind
    /// By project.
    private var chosenApps: [Firebase.Project.ID: String]
    private var allowedProjects: Set<Firebase.Project.ID>

    private var projectList: List<Firebase.Project>?
    private var appLists: [Firebase.Project.ID: List<Firebase.App>] = [:]
    private var appsProblems: [Firebase.Project.ID: String] = [:]
    private var dashboards: [CrashQuery: CrashDashboard] = [:]
    private var dashboardProblems: [CrashQuery: String] = [:]
    private var allDetails: [DetailsKey: CrashDetails] = [:]

    /// Goes up when the person asks for new numbers. What was read in an earlier round is old then.
    private var round = 0
    /// The reading that counts. One that was cancelled can still be busy for a moment.
    private var readTask: Task<Void, Never>?
    private var loginTask: Task<Void, Never>?

    @ObservationIgnored private let account: any Firebase.AccountClient
    @ObservationIgnored private let projectsClient: any Firebase.ProjectsClient
    @ObservationIgnored private let appsClient: any Firebase.AppsClient
    @ObservationIgnored private let reader: CrashReader
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar

    /// With the `firebase` on this Mac.
    public convenience init() {
        let firebase = Firebase()
        self.init(
            account: firebase.account, projects: firebase.projects, apps: firebase.apps, crashlytics: firebase.crashlytics, defaults: .standard,
            now: Date.init, calendar: .autoupdatingCurrent
        )
    }

    init(
        account: any Firebase.AccountClient, projects: any Firebase.ProjectsClient, apps: any Firebase.AppsClient,
        crashlytics: any Firebase.CrashlyticsClient, defaults: UserDefaults, now: @escaping () -> Date, calendar: Calendar
    ) {
        self.account = account
        projectsClient = projects
        appsClient = apps
        reader = CrashReader(client: crashlytics)
        self.defaults = defaults
        self.now = now
        self.calendar = calendar
        selectedProjectID = defaults.string(forKey: Key.project)
        chosenApps = defaults.dictionary(forKey: Key.apps) as? [String: String] ?? [:]
        period = defaults.string(forKey: Key.period).flatMap(CrashPeriod.init) ?? .week
        chosenKind = defaults.string(forKey: Key.kind).flatMap(CrashKind.init) ?? .crashes
        allowedProjects = Set(defaults.stringArray(forKey: Key.allowed) ?? [])
        // Known at once, so the window can open on the right screen.
        if !account.isInstalled { setupProblem = .missing }
    }

    // MARK: What shows

    /// From A to Z. Nil until they are read.
    public var projects: [Firebase.Project]? { projectList?.items }
    public var selectedProject: Firebase.Project? { projects?.first { $0.id == selectedProjectID } }

    /// Those of the selected project: first Apple's, then Android's and the web's. Nil until they are read.
    public var apps: [Firebase.App]? { selectedProjectID.flatMap { appLists[$0]?.items } }
    public var appsProblem: String? { selectedProjectID.flatMap { appsProblems[$0] } }

    public var selectedApp: Firebase.App? {
        guard let selectedProjectID, let apps else { return nil }
        return apps.first { $0.id.description == chosenApps[selectedProjectID] } ?? apps.first
    }

    public func select(app: Firebase.AppID) {
        guard let selectedProjectID else { return }
        chosenApps[selectedProjectID] = app.description
        defaults.set(chosenApps, forKey: Key.apps)
        openIssue = nil
    }

    /// What the person chose, or the first kind of an app that doesn't have that one.
    public var kind: CrashKind {
        get {
            guard let platform = selectedApp?.id.platform else { return chosenKind }
            let choices = CrashKind.choices(for: platform)
            return choices.contains(chosenKind) ? chosenKind : choices[0]
        }
        set {
            chosenKind = newValue
            defaults.set(newValue.rawValue, forKey: Key.kind)
        }
    }

    /// What the numbers count. Nil while there are none to read.
    public var query: CrashQuery? {
        guard !needsPermission, let app = selectedApp else { return nil }
        return CrashQuery(app: app.id, period: period, kind: kind)
    }

    /// Nil until its first numbers are read.
    public var dashboard: CrashDashboard? { query.flatMap { dashboards[$0] } }
    /// Why the numbers couldn't be read. Those of the time before stay.
    public var dashboardProblem: String? { query.flatMap { dashboardProblems[$0] } }

    /// Those of the open issue. Nil until Tug starts to read them.
    public var details: CrashDetails? {
        guard let query, let openIssue else { return nil }
        return allDetails[DetailsKey(query: query, issue: openIssue.id)]
    }

    // MARK: Permission

    /// Each project is asked for once, because the first read turns on the Crashlytics API there when it is off.
    public var needsPermission: Bool { selectedProjectID.map { !allowedProjects.contains($0) } ?? false }

    public func allowReading() {
        guard let selectedProjectID else { return }
        allowedProjects.insert(selectedProjectID)
        defaults.set(allowedProjects.sorted(), forKey: Key.allowed)
    }

    // MARK: Reading

    public var isReading: Bool { readTask != nil }

    /// The window reads when it opens, and again whenever this changes.
    public var readTrigger: Trigger {
        Trigger(
            project: selectedProjectID, app: selectedProjectID.flatMap { chosenApps[$0] }, period: period, kind: chosenKind,
            issue: openIssue?.id, isAllowed: !needsPermission, round: round
        )
    }

    /// For the person, who wants new numbers now.
    public func refresh() {
        if !isReading { round += 1 }
    }

    /// Reads what shows, as far as it is missing or old. A new reading ends the one before, which may still be busy: when
    /// `readTrigger` changes, the window starts the new one first. So each reading runs in a task of its own.
    public func read() async {
        readTask?.cancel()
        let task = Task { await readWhatShows() }
        readTask = task
        // Closing the window cancels the caller, and that ends the reading.
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if readTask == task { readTask = nil }
    }

    private func readWhatShows() async {
        // Without `firebase` or a login, the rest would only fail too.
        if setupProblem != nil { await readProjects() }
        guard setupProblem == nil, !Task.isCancelled else { return }

        async let list: Void = readProjects()
        let query = await readFirst()
        await list
        guard let query, setupProblem == nil, !Task.isCancelled else { return }
        if let openIssue { await readDetails(of: openIssue.id, query) } else { await readRest(of: query) }
    }

    /// The apps, and then the numbers of one. Returns what they count, or nil when there are none.
    private func readFirst() async -> CrashQuery? {
        guard let selectedProjectID else { return nil }
        await readApps(of: selectedProjectID)
        guard !Task.isCancelled, let query else { return nil }
        return await readNumbers(of: query) ? query : nil
    }

    private func isOld(_ readAt: Date, _ round: Int) -> Bool {
        round < self.round || now().timeIntervalSince(readAt) >= Self.timeUntilOld
    }

    /// What to tell the person. A problem with the setup shows as that, and a cancelled run is none.
    private func words(for error: Firebase.Error) -> String? {
        switch error {
        case .notInstalled: setupProblem = .missing
        case .outdated(let tool): setupProblem = .outdated(tool)
        case .loggedOut: setupProblem = .loggedOut
        case .cancelled: break
        case .timedOut, .notFound, .notSupported, .failed: return error.message
        }
        return nil
    }

    private func readProjects() async {
        if setupProblem == nil, let projectList, !isOld(projectList.readAt, projectList.round) { return }
        let (readAt, round) = (now(), round)
        projectsProblem = nil
        let result = await attempt { [projectsClient] () async throws(Firebase.Error) in try await projectsClient.list() }
        guard !Task.isCancelled else { return }

        switch result {
        case .success(let projects):
            // It may be another account now, which doesn't see the same.
            if setupProblem != nil { forgetEverything() }
            projectList = List(items: projects.sorted(by: \.title, \.id), readAt: readAt, round: round)
            if !projects.contains(where: { $0.id == selectedProjectID }) { selectedProjectID = nil }
        case .failure(let error):
            projectsProblem = words(for: error)
        }
    }

    private func forgetEverything() {
        setupProblem = nil
        projectList = nil
        (appLists, appsProblems) = ([:], [:])
        (dashboards, dashboardProblems, allDetails) = ([:], [:], [:])
        openIssue = nil
    }

    private func readApps(of project: Firebase.Project.ID) async {
        if let list = appLists[project], !isOld(list.readAt, list.round) { return }
        let (readAt, round) = (now(), round)
        appsProblems[project] = nil
        let result = await attempt { [appsClient] () async throws(Firebase.Error) in try await appsClient.list(in: project) }
        guard !Task.isCancelled else { return }

        switch result {
        case .success(let apps):
            let sorted = Firebase.Platform.inOrder.flatMap { platform in
                apps.filter { $0.id.platform == platform }.sorted(by: \.title, \.id.description)
            }
            appLists[project] = List(items: sorted, readAt: readAt, round: round)
        case .failure(let error):
            appsProblems[project] = words(for: error)
        }
    }

    /// The numbers on top and the issues. Returns false when they can't be read: then the rest can't either.
    private func readNumbers(of query: CrashQuery) async -> Bool {
        let old = dashboards[query]
        if let old, !isOld(old.readAt, old.round) { return true }
        let (readAt, round) = (now(), round)
        let bars = query.period.bars(until: readAt, calendar: calendar)
        let time = DateInterval(start: bars[0].start, end: bars[bars.count - 1].end)
        dashboardProblems[query] = nil
        do throws(Firebase.Error) {
            async let issues = attempt { [reader] () async throws(Firebase.Error) in try await reader.issues(of: query, in: time) }
            let summary = try await reader.summary(of: query, in: time)
            let found = try await issues.get()
            guard !Task.isCancelled else { return false }

            let oldEvents = Dictionary(uniqueKeysWithValues: old?.bars.map { ($0.id, $0.events) } ?? [])
            dashboards[query] = CrashDashboard(
                readAt: readAt, summary: summary, issues: found, versions: old?.versions,
                bars: bars.map { CrashBar(time: $0, events: oldEvents[$0.start] ?? nil) }, round: round,
                missing: Set([.versions] + bars.indices.map(CrashDashboard.Part.bar))
            )
            if let openIssue, let new = found.rows.first(where: { $0.id == openIssue.id }) { self.openIssue = new }
            return true
        } catch {
            guard !Task.isCancelled else { return false }
            dashboardProblems[query] = words(for: error)
            return false
        }
    }

    /// The versions and the bars, the newest first.
    private func readRest(of query: CrashQuery) async {
        guard let dashboard = dashboards[query] else { return }
        let parts = ([.versions] + dashboard.bars.indices.reversed().map(CrashDashboard.Part.bar)).filter(dashboard.missing.contains)
        dashboards[query]?.problem = nil
        await readParts(parts) { [reader] part async throws(Firebase.Error) -> Change<CrashDashboard> in
            switch part {
            case .versions:
                let versions = try await reader.versions(of: query.app, in: dashboard.time)
                return { $0.versions = versions }
            case .bar(let index):
                let events = try await reader.events(of: query, in: dashboard.bars[index].time)
                return { $0.bars[index].events = events }
            }
        } take: { part, result in
            switch result {
            case .success(let change):
                dashboards[query].map { change(&dashboards[query, default: $0]) }
                dashboards[query]?.missing.remove(part)
            case .failure(let error):
                if let words = words(for: error) { dashboards[query]?.problem = words }
            }
        }
    }

    private func readDetails(of issue: Firebase.CrashIssue.ID, _ query: CrashQuery) async {
        guard let dashboard = dashboards[query] else { return }
        let key = DetailsKey(query: query, issue: issue)
        let old = allDetails[key]
        var details = old?.dashboard == dashboard.id ? old! : CrashDetails(events: old?.events, shares: old?.shares ?? [:], dashboard: dashboard.id)
        details.problem = nil
        allDetails[key] = details
        let parts = ([.events] + CrashSplit.allCases.map(CrashDetails.Part.shares)).filter(details.missing.contains)
        await readParts(parts) { [reader] part async throws(Firebase.Error) -> Change<CrashDetails> in
            switch part {
            case .events:
                let events = try await reader.latestEvents(of: issue, in: query.app, dashboard.time)
                return { $0.events = events }
            case .shares(let split):
                let shares = try await reader.shares(split, of: issue, in: query.app, dashboard.time)
                return { $0.shares[split] = shares }
            }
        } take: { part, result in
            switch result {
            case .success(let change):
                allDetails[key].map { change(&allDetails[key, default: $0]) }
                allDetails[key]?.missing.remove(part)
            case .failure(let error):
                if let words = words(for: error) { allDetails[key]?.problem = words }
            }
        }
    }

    /// Reads the parts of a page, and takes each as soon as it is there. When as many failed as run at once, the others would most
    /// likely fail too, as without a network.
    private func readParts<Part: Sendable, Page>(
        _ parts: [Part], read: @escaping @Sendable (Part) async throws(Firebase.Error) -> Change<Page>,
        take: (Part, Result<Change<Page>, Firebase.Error>) -> Void
    ) async {
        await withTaskGroup(of: (Part, Result<Change<Page>, Firebase.Error>).self) { group in
            let answer: @Sendable (Part) async -> (Part, Result<Change<Page>, Firebase.Error>) = { part in
                (part, await attempt { () async throws(Firebase.Error) in try await read(part) })
            }
            for part in parts.prefix(Self.mostAtOnce) { group.addTask { await answer(part) } }
            var waiting = parts.dropFirst(Self.mostAtOnce)
            var failures = 0
            for await (part, result) in group {
                // Answers that already wait still come after the person selected something else.
                guard !Task.isCancelled else { return }
                take(part, result)
                if case .failure = result { failures += 1 }
                if failures < Self.mostAtOnce, setupProblem == nil, let next = waiting.popFirst() {
                    group.addTask { await answer(next) }
                }
            }
        }
    }

    // MARK: Setup

    /// For when Tug comes to the front: the person may have installed `firebase`, or logged in, in Terminal.
    public func recheckSetup() async {
        guard setupProblem != nil, loginState == .idle, !isReading else { return }
        await read()
    }

    /// Asks Google for a page where the person logs in. The page gives them a code for `finishLogin`.
    public func startLogin() async {
        guard loginState == .idle else { return }
        loginState = .starting
        loginError = nil
        await inLoginTask { [account] () async throws(Firebase.Error) in
            try await account.startLogIn()
        } then: { [self] session in
            loginState = .waiting(session)
        }
    }

    /// Logs in with the code from the page, and then reads what shows. `firebase` ends the login after a wrong code.
    public func finishLogin(code: String) async {
        guard case .waiting = loginState else { return }
        loginState = .finishing
        await inLoginTask { [account] () async throws(Firebase.Error) in
            try await account.finishLogIn(code: code)
        } then: { [self] in
            loginState = .idle
            await read()
        }
    }

    public func cancelLogin() {
        loginTask?.cancel()
        loginTask = nil
        loginState = .idle
    }

    private func inLoginTask<Value: Sendable>(
        _ work: @escaping @Sendable () async throws(Firebase.Error) -> Value, then: @escaping (Value) async -> Void
    ) async {
        let task = Task {
            let result = await attempt(work)
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let value): await then(value)
            case .failure(let error):
                loginState = .idle
                loginError = error.message
            }
        }
        loginTask = task
        await task.value
    }
}

extension Firebase.Platform {
    fileprivate static let inOrder: [Self] = [.apple, .android, .web]
}

extension Sequence {
    /// By the text that people see, in the order of the Finder, and then by one that is never the same.
    fileprivate func sorted(by title: (Element) -> String, _ id: (Element) -> String) -> [Element] {
        sorted { a, b in
            let order = title(a).localizedStandardCompare(title(b))
            return order == .orderedSame ? id(a) < id(b) : order == .orderedAscending
        }
    }
}

extension Firebase.Project {
    public var title: String { name ?? id }
}

extension Firebase.App {
    public var title: String { name ?? bundleID ?? id.description }
}
