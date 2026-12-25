import Foundation
import struct JiraWrapper.Jira
import Observation

/// The open work of a person in Jira. It reads only while the window is open, changes nothing in Jira, and keeps what it read in memory
/// only.
@MainActor @Observable
public final class JiraStore {
    /// Why nothing can be read until the person sets up `acli`.
    public enum SetupProblem: Equatable, Sendable { case missing, loggedOut }
    /// `waiting` is for the person, who accepts in the browser.
    public enum LoginState: Equatable, Sendable { case idle, waiting }
    /// `reason`: why Jira refused the name.
    public enum Found: Equatable, Sendable { case people([JiraPerson]), nobody(reason: String?) }

    /// What the person chose to see.
    public struct Trigger: Hashable, Sendable {
        fileprivate let person: Tracker.User.ID?
        fileprivate let round: Int
    }

    /// What was read for one person.
    private struct Lists {
        var work: [Tracker.WorkItem]?
        var workProblem: String?
        var mentionsProblem: String?
        /// When the last reading without a problem started, and in which round.
        var readAt: Date?
        var round = 0
    }

    /// What the preferences keep for each login.
    private struct Saved: Codable {
        var marks: MentionMarks
        /// The last one that the person chose is at the end.
        var chosen: [JiraPerson] = []
    }

    private static let mostWorkItems = 100
    private static let mostTeammates = 30
    private static let mostChosen = 10
    private static let timeUntilOld: TimeInterval = 10 * 60
    /// A Mac that just woke up often has no network yet.
    private static let timeAfterFailure: TimeInterval = 60

    /// Known at once when `acli` is missing.
    public private(set) var setupProblem: SetupProblem?
    public private(set) var loginState = LoginState.idle
    /// Why the last login failed.
    public private(set) var loginError: String?

    /// Who is logged in. Nil until Jira says so.
    public private(set) var me: JiraPerson?
    /// Whose work shows. Nil: the one who is logged in.
    public private(set) var person: JiraPerson?

    private var login: Tracker.Login?
    private var saved: Saved?
    /// By account ID. Nil: me, because my work can be read before anyone knows who I am.
    private var allLists: [Tracker.User.ID?: Lists] = [:]
    private var teammates: [JiraPerson] = []
    private var wantsTeammates = true

    /// Goes up when the lists should be read again. What was read in an earlier round is old then.
    private var round = 0
    /// The reading that counts. One that was cancelled can still be busy for a moment.
    private var readTask: Task<Void, Never>?
    private var loginTask: Task<Void, Never>?

    @ObservationIgnored private let account: any Tracker.AccountClient
    @ObservationIgnored private let workItems: any Tracker.WorkItemsClient
    @ObservationIgnored private let comments: any Tracker.CommentsClient
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date

    /// With the `acli` on this Mac.
    public convenience init() {
        let jira = Jira()
        self.init(account: jira.account, workItems: jira.workItems, comments: jira.comments, defaults: .standard, now: Date.init)
    }

    init(
        account: any Tracker.AccountClient, workItems: any Tracker.WorkItemsClient, comments: any Tracker.CommentsClient,
        defaults: UserDefaults, now: @escaping () -> Date
    ) {
        self.account = account
        self.workItems = workItems
        self.comments = comments
        self.defaults = defaults
        self.now = now
        // Known at once, so the window can open on the right screen.
        if !account.isInstalled { setupProblem = .missing }
    }

    // MARK: What shows

    private var lists: Lists? { allLists[person?.id] }

    /// The last updated first. Nil until it is read.
    public func work(in category: Tracker.Status.Category) -> [Tracker.WorkItem]? {
        lists?.work?.filter { $0.status.category == category }
    }

    /// Whether there can be more work than Tug asks for.
    public var isWorkCut: Bool { (lists?.work?.count ?? 0) >= Self.mostWorkItems }

    /// Why the work couldn't be read. That of the time before stays.
    public var workProblem: String? { lists?.workProblem }
    public var mentionsProblem: String? { lists?.mentionsProblem }
    /// When the last reading without a problem started.
    public var readAt: Date? { lists?.readAt }

    // MARK: The person

    /// Those with open work in my projects, and those that I chose, from A to Z.
    public var people: [JiraPerson] {
        (teammates + (saved?.chosen ?? [])).oneOfEach.fromAToZ.filter { $0.id != me?.id }
    }

    /// Nil: the one who is logged in.
    public func show(_ person: JiraPerson?) {
        self.person = person?.id == me?.id ? nil : person
    }

    /// Those with this full name or email address who have work, or else who reported some: Jira can't list people.
    public func find(_ text: String) async -> Found {
        guard text.contains(where: { !$0.isWhitespace }) else { return .nobody(reason: nil) }
        var reason: String?
        for (role, person) in [(JiraQuery.Role.assignee, \Tracker.WorkItem.assignee), (.reporter, \.reporter)] {
            switch await search(JiraQuery.items(whose: role, is: text)) {
            case .success(let items):
                let people = items.compactMap { $0[keyPath: person].map(JiraPerson.init) }.oneOfEach
                if !people.isEmpty { return .people(people.fromAToZ) }
            case .failure(let error):
                reason = reason ?? words(for: error)
            }
        }
        return .nobody(reason: reason)
    }

    /// Shows someone from `find`, and keeps them among the people.
    public func choose(_ person: JiraPerson) {
        show(person)
        guard self.person != nil, let chosen = saved?.chosen.filter({ $0.id != person.id }) else { return }
        saved?.chosen = (chosen + [person]).suffix(Self.mostChosen)
        save()
    }

    // MARK: Reading

    public var isReading: Bool { readTask != nil }

    /// The window calls `keepFresh` when it opens, and again whenever this changes.
    public var readTrigger: Trigger { Trigger(person: person?.id, round: round) }

    /// For the person, who wants to see what is new now.
    public func refresh() {
        guard !isReading else { return }
        wantsTeammates = true
        round += 1
    }

    /// For when Tug comes to the front. The person may have installed `acli`, or logged in, in Terminal.
    public func cameToFront() {
        guard !isReading, loginState == .idle, setupProblem != nil || isOld(lists) else { return }
        round += 1
    }

    /// For when the window closes. The next time, it opens on me, with everything read again.
    public func leave() {
        person = nil
        wantsTeammates = true
        round += 1
    }

    /// Reads what shows, and starts a new round when it is old. That changes `readTrigger`, so the window calls this again.
    public func keepFresh(wait: @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }) async {
        await read()
        guard setupProblem == nil, !Task.isCancelled else { return }
        let age = isOld(lists) ? nil : readAt.map { now().timeIntervalSince($0) }
        await wait(.seconds(age.map { Self.timeUntilOld - $0 } ?? Self.timeAfterFailure))
        if !Task.isCancelled { round += 1 }
    }

    /// Reads what shows, if it is missing or old. A new reading ends the one before, which may still be busy: when `readTrigger` changes,
    /// the window starts the new one first. So each reading runs in a task of its own.
    public func read() async {
        readTask?.cancel()
        let task = Task { await readWhatShows() }
        readTask = task
        // Closing the window cancels the caller, and that ends the reading.
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if readTask == task { readTask = nil }
    }

    private func isOld(_ lists: Lists?) -> Bool {
        guard let lists, let readAt = lists.readAt else { return true }
        return lists.round < round || now().timeIntervalSince(readAt) >= Self.timeUntilOld
    }

    private func readWhatShows() async {
        guard setupProblem != nil || isOld(lists) else { return }
        let (start, round) = (now(), round)
        // Without `acli` or a login, the rest would only fail too.
        guard await readLogin() else { return }

        // Whose it is can change while Jira answers.
        let shown = person?.id
        async let hasWork = readWork(of: shown)
        let hasMentions = await readMentions(of: shown)
        guard await hasWork, hasMentions else { return }
        allLists[shown]?.readAt = start
        allLists[shown]?.round = round
        await readTeammates()
    }

    /// What to tell the person. A problem with the setup shows as that, and a cancelled run is none.
    private func words(for error: Tracker.Error) -> String? {
        switch error {
        case .notInstalled: setupProblem = .missing
        case .loggedOut: setupProblem = .loggedOut
        case .cancelled: break
        case .timedOut, .notFound, .needsTerminal, .notSupported, .failed: return error.message
        }
        return nil
    }

    /// Returns false when nothing can be read.
    private func readLogin() async -> Bool {
        let result = await attempt { [account] () async throws(Tracker.Error) in try await account.currentLogin() }
        guard !Task.isCancelled else { return false }
        switch result {
        case .success(let login?):
            use(login)
            return true
        case .success(nil):
            setupProblem = .loggedOut
        case .failure(let error):
            allLists[person?.id, default: Lists()].workProblem = words(for: error)
        }
        return false
    }

    /// Another login doesn't see the same, and on its site the same key can be something else.
    private func use(_ login: Tracker.Login) {
        setupProblem = nil
        guard login != self.login else { return }
        self.login = login
        (allLists, teammates, wantsTeammates) = ([:], [], true)
        (me, person) = (nil, nil)
        let data = defaults.data(forKey: Self.key(of: login))
        saved = data.flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved(marks: MentionMarks(since: now()))
        save()
    }

    private static func key(of login: Tracker.Login) -> String { "jira \(login.id)" }

    private func save() {
        guard let login else { return }
        defaults.set(try? JSONEncoder().encode(saved), forKey: Self.key(of: login))
    }

    private func search(_ query: String) async -> Result<[Tracker.WorkItem], Tracker.Error> {
        await attempt { [workItems] () async throws(Tracker.Error) in
            try await workItems.search(matching: query, limit: Self.mostWorkItems)
        }.flatMap(ofThisLogin)
    }

    /// `acli` has one login in use for the whole Mac, and the person can change it in Terminal at any time.
    private func ofThisLogin(_ items: [Tracker.WorkItem]) -> Result<[Tracker.WorkItem], Tracker.Error> {
        let sites = items.compactMap { $0.url.host()?.lowercased() }
        guard let login, let other = sites.first(where: { $0 != login.site.lowercased() }) else { return .success(items) }
        return .failure(.failed("acli is logged in to \(other) now"))
    }

    private func readWork(of person: Tracker.User.ID?) async -> Bool {
        let result = if let person {
            await search(JiraQuery.work(of: person))
        } else {
            await attempt { [workItems] () async throws(Tracker.Error) in
                try await workItems.assignedToMe(limit: Self.mostWorkItems)
            }.flatMap(ofThisLogin)
        }
        guard !Task.isCancelled else { return false }
        switch result {
        case .success(let items):
            allLists[person, default: Lists()].work = items
            allLists[person]?.workProblem = nil
            return true
        case .failure(let error):
            allLists[person, default: Lists()].workProblem = words(for: error)
            return false
        }
    }

    private func readMentions(of person: Tracker.User.ID?) async -> Bool {
        if person == nil, me == nil {
            let result = await attempt { [account] () async throws(Tracker.Error) in try await account.currentUser() }
            guard !Task.isCancelled else { return false }
            switch result {
            case .success(let user?):
                me = JiraPerson(user)
            case .success(nil):
                allLists[person, default: Lists()].mentionsProblem = """
                Jira doesn’t say who you are until you created a work item or have one, so Tug can’t look for your mentions.
                """
                return true
            case .failure(let error):
                allLists[person, default: Lists()].mentionsProblem = words(for: error)
                return false
            }
        }
        allLists[person, default: Lists()].mentionsProblem = nil
        return true
    }

    /// Only the menu needs them, so nothing says when they can't be read. The next reading tries again.
    private func readTeammates() async {
        guard wantsTeammates, let work = allLists[nil]?.work else { return }
        let projects = Set(work.map(\.key.project))
        var items: [Tracker.WorkItem] = []
        if !projects.isEmpty {
            let result = await search(JiraQuery.others(in: projects))
            guard !Task.isCancelled, case .success(let found) = result else { return }
            items = found
        }
        teammates = Array(items.compactMap { $0.assignee.map(JiraPerson.init) }.oneOfEach.prefix(Self.mostTeammates))
        wantsTeammates = false
    }

    // MARK: Login

    /// Opens the browser, where the person accepts, and then reads what shows.
    public func logIn(to address: String) async {
        guard loginState == .idle else { return }
        guard let site = JiraSite.host(in: address) else {
            loginError = "Enter the address of your site, such as mysite.atlassian.net."
            return
        }
        loginState = .waiting
        loginError = nil
        let task = Task {
            let result = await attempt { [account] () async throws(Tracker.Error) in try await account.logIn(site: site) }
            guard !Task.isCancelled else { return }
            loginState = .idle
            switch result {
            case .success: round += 1
            case .failure(.notInstalled): setupProblem = .missing
            case .failure(let error): loginError = error.message
            }
        }
        loginTask = task
        await task.value
    }

    public func cancelLogin() {
        loginTask?.cancel()
        loginTask = nil
        loginState = .idle
    }
}

extension JiraPerson {
    init(_ user: Tracker.User) { self.init(id: user.id, name: user.name) }
}

extension [JiraPerson] {
    /// The first of each account.
    fileprivate var oneOfEach: [JiraPerson] {
        var seen: Set<Tracker.User.ID> = []
        return filter { seen.insert($0.id).inserted }
    }

    /// In the order of the Finder. Two people can share a name.
    fileprivate var fromAToZ: [JiraPerson] {
        sorted { a, b in
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
    }
}
