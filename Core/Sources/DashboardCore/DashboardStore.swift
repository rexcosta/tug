import Foundation
import GHWrapper
import Observation

/// What the window shows, and what its controls do.
@MainActor @Observable
public final class DashboardStore {
    /// Why nothing can be read until the person sets up `gh`.
    public enum SetupProblem: Equatable, Sendable { case ghMissing, loggedOut }
    /// `waiting` is for the person, who must type the code on GitHub.
    public enum LoginState: Equatable, Sendable { case idle, starting, waiting(LoginCode) }
    /// `pinged` has the time of the last ping. Without an answer from GitHub, it is not sure that it arrived.
    public enum PingState: Equatable, Sendable { case unavailable, available, sending, pinged(at: Date, isSure: Bool) }

    private enum Key {
        static let owner = "selectedOwner"
        static let addedOwners = "addedOwners"
        static let pins = "pins"
        static let pings = "pings"
    }

    private struct Ping: Codable {
        var at: Date
        /// Whether GitHub confirmed it.
        var isSure: Bool
    }

    public private(set) var account: Account?
    /// Accounts the person added by name, besides their own and their organizations.
    public private(set) var addedOwners: [String]
    public private(set) var selectedOwner: String?
    public private(set) var setupProblem: SetupProblem?
    public private(set) var loginState = LoginState.idle
    /// Why the last login failed.
    public private(set) var loginError: String?
    /// Why the last refresh failed. The data of the last good one stays.
    public private(set) var refreshError: String?
    public private(set) var pingErrors: [PullRequest.ID: String] = [:]

    public var selectedRepositoryID: Repository.ID? {
        didSet {
            if selectedRepositoryID != oldValue { selectFirstPR() }
        }
    }
    public var selectedPRID: PullRequest.ID?
    /// What a reminder was about, if GitHub no longer lists it as open.
    public var notFound: ReminderSubject?

    private var snapshots: [String: Snapshot] = [:]
    private var pins: [String: [String]]
    private var pinging: Set<PullRequest.ID> = []
    /// The last ping of each PR that cannot be pinged again yet.
    private var pings: [PullRequest.ID: Ping]
    private var refreshTask: Task<Void, Never>?
    private var loginTask: Task<Void, Never>?
    private var loginAttempt = 0
    /// What a reminder is about, until the data shows whether it is still open.
    private var target: ReminderSubject?

    @ObservationIgnored private let client: GitHubClient
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date

    public init(client: GitHubClient, defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.client = client
        self.defaults = defaults
        self.now = now
        addedOwners = defaults.stringArray(forKey: Key.addedOwners) ?? []
        pins = defaults.dictionary(forKey: Key.pins) as? [String: [String]] ?? [:]
        pings = defaults.data(forKey: Key.pings).flatMap { try? JSONDecoder().decode([PullRequest.ID: Ping].self, from: $0) } ?? [:]
        // Known at once, so the window can open on the right screen.
        if !client.isInstalled { setupProblem = .ghMissing }
    }

    // MARK: What shows

    public var owners: [String] {
        guard let account else { return [] }
        let own = [account.viewer] + account.organizations
        return own + addedOwners.filter { added in !own.contains { isSameLogin($0, added) } }
    }

    public var isRefreshing: Bool { refreshTask != nil }
    public var snapshot: Snapshot? { selectedOwner.flatMap { snapshots[$0] } }
    public var sections: Snapshot.Sections? { snapshot?.sections(pins: currentPins) }
    public var selectedRepository: Repository? { snapshot?.repositories.first { $0.id == selectedRepositoryID } }
    public var selectedPR: PullRequest? { selectedRepository?.prs.first { $0.id == selectedPRID } }

    // MARK: Refresh

    /// Reads the selected account again. A call during a refresh waits for that one.
    public func refresh() async {
        await (refreshTask ?? startRefresh()).value
    }

    @discardableResult
    private func startRefresh() -> Task<Void, Never> {
        let task = Task {
            await load()
            // A cancelled refresh has already been replaced.
            if !Task.isCancelled { refreshTask = nil }
        }
        refreshTask = task
        return task
    }

    /// Refreshes now and then at every interval, until the task is cancelled.
    public func keepFresh(every interval: Duration = .seconds(300)) async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: interval)
        }
    }

    private func load() async {
        do {
            let account = try await client.account()
            try Task.checkCancellation()

            // Another login may see other repositories, and has other roles.
            if account.viewer != self.account?.viewer { snapshots = [:] }
            self.account = account
            setupProblem = nil
            // The person logged in somewhere else meanwhile.
            if loginState != .idle { cancelLogin() }
            let owner = ownerToShow(account)
            selectedOwner = owner

            let snapshot = try await client.snapshot(of: owner, viewer: account.viewer, now: now(), previous: snapshots[owner])
            try Task.checkCancellation()

            snapshots[owner] = snapshot
            refreshError = nil
            repairSelection()
            if !reachTarget(), let target {
                notFound = target
                self.target = nil
            }
        } catch {
            guard !Task.isCancelled else { return }

            switch error {
            case GitHubError.ghMissing: setupProblem = .ghMissing
            case GitHubError.loggedOut: setupProblem = .loggedOut
            default:
                setupProblem = nil
                refreshError = describe(error)
            }
        }
    }

    private func ownerToShow(_ account: Account) -> String {
        let wanted = [target?.owner, selectedOwner, defaults.string(forKey: Key.owner)].compactMap { $0 }
        return wanted.first(where: owners.contains) ?? account.organizations.first ?? account.viewer
    }

    private func describe(_ error: any Error) -> String {
        (error as? GitHubError)?.message ?? error.localizedDescription
    }

    // MARK: Setup

    /// For when the app comes to the front: the person may have installed `gh`, or logged in,
    /// in another app. A login in the browser needs no check, because `gh` waits for it.
    public func recheckSetup() async {
        guard setupProblem != nil, loginState == .idle else { return }
        await refresh()
    }

    /// Logs in through the browser and then shows the dashboard.
    public func logIn() async {
        guard loginState == .idle else { return }

        loginState = .starting
        loginError = nil
        loginAttempt += 1
        let attempt = loginAttempt

        let task = Task {
            do {
                try await client.logIn { code in
                    Task { @MainActor in self.show(code, of: attempt) }
                }
                try Task.checkCancellation()
                loginState = .idle
                // A refresh from before the login would still say that there is none.
                refreshTask?.cancel()
                await startRefresh().value
            } catch {
                guard !Task.isCancelled else { return }
                loginState = .idle
                loginError = describe(error)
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

    private func show(_ code: LoginCode, of attempt: Int) {
        if attempt == loginAttempt, loginState == .starting { loginState = .waiting(code) }
    }

    // MARK: Accounts

    /// Shows an account, with the data it had last time, and starts to read it again.
    public func select(owner: String) {
        guard owner != selectedOwner else { return }

        refreshTask?.cancel()
        if target?.owner != owner { target = nil }
        selectedOwner = owner
        defaults.set(owner, forKey: Key.owner)
        refreshError = nil
        selectedRepositoryID = nil
        repairSelection()
        startRefresh()
    }

    /// Adds a user or organization by name and shows it. Returns why it could not.
    public func addOwner(_ name: String) async -> String? {
        let name = name.trimmingCharacters(in: CharacterSet(charactersIn: "@").union(.whitespacesAndNewlines))

        do {
            guard !name.isEmpty, let login = try await client.canonicalLogin(of: name) else {
                return "GitHub has no account named \(name)"
            }
            if !owners.contains(login) {
                addedOwners.append(login)
                defaults.set(addedOwners, forKey: Key.addedOwners)
            }
            select(owner: login)
            return nil
        } catch {
            return describe(error)
        }
    }

    public func removeOwner(_ name: String) {
        addedOwners.removeAll { $0 == name }
        defaults.set(addedOwners, forKey: Key.addedOwners)

        if selectedOwner == name, let account {
            select(owner: account.organizations.first ?? account.viewer)
        }
    }

    // MARK: Selection

    /// Goes to what a reminder is about. If the data does not have it, GitHub is asked again
    /// before `notFound` says so.
    public func show(_ subject: ReminderSubject) {
        notFound = nil
        target = subject
        if owners.contains(subject.owner) { select(owner: subject.owner) }
        if !reachTarget(), account != nil, !isRefreshing { startRefresh() }
    }

    private func reachTarget() -> Bool {
        guard let target, let snapshot, snapshot.owner == target.owner,
            let repository = snapshot.repositories.first(where: { $0.name == target.repo })
        else { return false }

        let pr = repository.prs.first { $0.number == target.number }
        guard pr != nil || target.number == nil else { return false }

        selectedRepositoryID = repository.id
        if let pr { selectedPRID = pr.id }
        self.target = nil
        return true
    }

    /// Keeps the selection while it exists; otherwise selects the first repository with PRs.
    private func repairSelection() {
        guard let sections else { return }
        let repositories = sections.pinned + sections.others + sections.withoutPRs

        if selectedRepository == nil {
            selectedRepositoryID = (repositories.first { !$0.prs.isEmpty } ?? repositories.first)?.id
        }
        if selectedPR == nil {
            selectFirstPR()
        }
    }

    private func selectFirstPR() {
        let groups = snapshot.flatMap { snapshot in selectedRepository?.groupedPRs(viewer: snapshot.viewer) }
        selectedPRID = (groups?.mine.first ?? groups?.others.first)?.id
    }

    // MARK: Pins

    private var currentPins: Set<String> { Set(selectedOwner.flatMap { pins[$0] } ?? []) }

    public func isPinned(_ repository: Repository) -> Bool {
        currentPins.contains(repository.name)
    }

    public func togglePin(_ repository: Repository) {
        guard let selectedOwner else { return }
        pins[selectedOwner] = currentPins.symmetricDifference([repository.name]).sorted()
        defaults.set(pins, forKey: Key.pins)
    }

    // MARK: Ping

    /// How long after a ping the same PR can be pinged again.
    public static let timeBetweenPings: TimeInterval = 2 * 24 * 60 * 60

    public func pingState(of pr: PullRequest) -> PingState {
        if pinging.contains(pr.id) { return .sending }
        guard let snapshot else { return .unavailable }
        if let ping = pings[pr.id], snapshot.fetchedAt.timeIntervalSince(ping.at) <= Self.timeBetweenPings {
            return .pinged(at: ping.at, isSure: ping.isSure)
        }
        return pr.canPing(viewer: snapshot.viewer, at: snapshot.fetchedAt) ? .available : .unavailable
    }

    /// Posts the reminder comment, once.
    public func ping(_ pr: PullRequest) async {
        guard let snapshot, pingState(of: pr) == .available else { return }

        let at = now()
        pinging.insert(pr.id)
        pingErrors[pr.id] = nil
        // Saved before it is sent: the app can end before GitHub answers.
        remember(Ping(at: at, isSure: false), of: pr.id)
        defer { pinging.remove(pr.id) }

        do {
            try await client.comment(pr.pingText(viewer: snapshot.viewer), on: pr)
            remember(Ping(at: at, isSure: true), of: pr.id)
        } catch GitHubError.timedOut {
            // It may have arrived, so it counts.
        } catch {
            remember(nil, of: pr.id)
            pingErrors[pr.id] = describe(error)
        }
    }

    private func remember(_ ping: Ping?, of id: PullRequest.ID) {
        pings = pings.filter { now().timeIntervalSince($0.value.at) <= Self.timeBetweenPings }
        pings[id] = ping
        defaults.set(try? JSONEncoder().encode(pings), forKey: Key.pings)
    }
}
