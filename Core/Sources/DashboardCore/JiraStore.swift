import Foundation
import struct JiraWrapper.Jira
import Observation

/// The open work of a person in Jira, and the comments that mention them. It reads only while the window is open, changes nothing in
/// Jira, and keeps what it read in memory only.
@MainActor @Observable
public final class JiraStore {
    /// Why nothing can be read until the person sets up `acli`.
    public enum SetupProblem: Equatable, Sendable { case missing, loggedOut }
    /// `waiting` is for the person, who accepts in the browser.
    public enum LoginState: Equatable, Sendable { case idle, waiting }
    /// `reason`: why Jira refused the name.
    public enum Found: Equatable, Sendable { case people([FoundPerson]), nobody(reason: String?) }

    /// Two people can share a name. So there is a work item of each, the one that changed last.
    public struct FoundPerson: Equatable, Identifiable, Sendable {
        public let person: JiraPerson
        public let item: Tracker.WorkItem
        public var id: Tracker.User.ID { person.id }
    }

    /// Work items whose comments couldn't be read.
    public struct Unreadable: Equatable, Sendable {
        public let count: Int
        public let reason: String
    }

    /// What the person chose to see.
    public struct Trigger: Hashable, Sendable {
        fileprivate let person: Tracker.User.ID?
        fileprivate let round: Int
    }

    /// A row, or the work item of a reminder, which can be in no list. The same one can be in both parts of the list.
    public enum Selection: Hashable, Sendable {
        case mention(Tracker.WorkItemKey), work(Tracker.WorkItemKey), reminder(Tracker.WorkItemKey, ReminderSubject)

        public var key: Tracker.WorkItemKey {
            switch self {
            case .mention(let key), .work(let key), .reminder(let key, _): key
            }
        }
    }

    /// The selected work item. What the lists have shows at once, and the rest once it is read.
    public struct Page: Equatable, Sendable {
        public var key: Tracker.WorkItemKey
        public var title: String?
        /// With `details` once it is read.
        public var item: Tracker.WorkItem?
        /// The newest 100, oldest first. Nil until they are read.
        public var comments: [Tracker.Comment]?
        /// From a mention: the newest comment that mentions the person. There the page in the browser opens.
        public var focus: Tracker.Comment.ID?
        public var url: URL?
        /// Why it couldn't be read. What was there before stays.
        public var problem: String?
    }

    /// What decides which work item is read.
    public struct ItemTrigger: Hashable, Sendable {
        fileprivate let selection: Selection?
        fileprivate let round: Int
        fileprivate let login: Tracker.Login?
    }

    /// When a reading without a problem started, and in which round.
    private struct Stamp {
        let at: Date
        let round: Int
    }

    /// What was read for one person.
    private struct Lists {
        var work: [Tracker.WorkItem]?
        var workProblem: String?
        /// Those with a comment that mentions the person, however old it is.
        var mentioning: [Tracker.WorkItem] = []
        /// Whether Tug went through the comments of all of them once.
        var hasMentions = false
        var unreadable: Unreadable?
        var mentionsProblem: String?
        var read: Stamp?
    }

    /// A work item that was selected.
    private struct Details {
        var item: Tracker.WorkItem?
        var problem: String?
        var read: Stamp?
    }

    /// The comments of a work item.
    private struct Thread {
        /// The newest 100, oldest first. Nil when Tug didn't read them, because nothing on the work item changed while a mention shows.
        var comments: [Tracker.Comment]?
        /// Changes from before this are known.
        var checkedAt: Date
    }

    /// What the preferences keep for each login.
    private struct Saved: Codable {
        var marks: MentionMarks
        /// The last one that the person chose is at the end.
        var chosen: [JiraPerson] = []
    }

    private static let mostWorkItems = 100
    /// Jira doesn't send more.
    private static let mostComments = 100
    /// Each run is a process of its own.
    private static let mostAtOnce = 6
    /// Jira's search can be a little behind, and its clock can differ from the one of this Mac.
    private static let minutesToSpare = 5
    private static let mostTeammates = 30
    private static let mostChosen = 10
    private static let timeUntilOld: TimeInterval = 10 * 60
    private static let timeUntilItemIsOld: TimeInterval = 5 * 60
    /// The arrow keys pass many rows.
    private static let timeUntilSelected: Duration = .milliseconds(300)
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
    public var selection: Selection? {
        didSet { if selection != oldValue { isSelectionSeen = false } }
    }

    private var login: Tracker.Login?
    private var saved: Saved?
    /// By account ID. Nil: me, because my work can be read before anyone knows who I am.
    private var allLists: [Tracker.User.ID?: Lists] = [:]
    /// For everyone's mentions: the same work item can mention several people.
    private var threads: [Tracker.WorkItemKey: Thread] = [:]
    private var allDetails: [Tracker.WorkItemKey: Details] = [:]
    /// Work items that the person opened, and when, until Tug knows the login of their site.
    private var opened: [ReminderSubject.Jira: Date] = [:]
    /// Whether the person stayed on the selected row.
    @ObservationIgnored private var isSelectionSeen = false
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
    public convenience init(defaults: UserDefaults = .standard) {
        let jira = Jira()
        self.init(account: jira.account, workItems: jira.workItems, comments: jira.comments, defaults: defaults, now: Date.init)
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

    /// The newest first. Nil until the first one is there, or until Tug knows that there is none.
    public var mentions: [JiraMention]? {
        let rows = mentions(of: person?.id)
        return rows.isEmpty && (lists?.hasMentions != true || unreadable != nil) ? nil : rows
    }

    /// Whether Tug looked, and nothing was found or left out.
    public var hasNoMentions: Bool { mentions?.isEmpty == true && !mayMissMentions }
    /// Why nobody could look for mentions. Those of the time before stay.
    public var mentionsProblem: String? { lists?.mentionsProblem }
    /// What is left out of the mentions, until the next refresh.
    public var unreadable: Unreadable? { lists?.unreadable }

    /// Whether there can be more mentions than Tug asks for: on more work items, or in older comments of one with many.
    public var mayMissMentions: Bool {
        guard let lists, lists.hasMentions else { return false }
        let found = lists.mentioning.map { threads[$0.key] }
        // The last updated come first. So when one of them didn't change while a mention shows, the ones that didn't come didn't either.
        let hasUnchanged = found.contains { $0 != nil && $0?.comments == nil }
        return found.count >= Self.mostWorkItems && !hasUnchanged || found.compactMap { $0?.comments }.contains { comments in
            comments.count >= Self.mostComments && comments.allSatisfy { $0.createdAt >= cutoff }
        }
    }

    /// Comments from before this don't show.
    private var cutoff: Date { now().addingTimeInterval(-Double(JiraQuery.days) * 24 * 60 * 60) }

    private func mentions(of person: Tracker.User.ID?) -> [JiraMention] {
        guard let id = person ?? me?.id, let items = allLists[person]?.mentioning else { return [] }
        return items.compactMap { item in
            threads[item.key]?.comments.flatMap { JiraMention(item, $0, of: id, since: cutoff) }
        }.newestFirst
    }
    /// When the last reading without a problem started.
    public var readAt: Date? { lists?.read?.at }

    // MARK: The selected work item

    public var page: Page? {
        guard let selection else { return nil }
        let key = selection.key
        var page = Page(key: key)
        if case .reminder(_, let subject) = selection {
            (page.title, page.url) = (subject.title, subject.url)
            guard isOnThisSite(selection) else {
                page.problem = login.map { "This work item is on \(subject.jira?.site ?? "another site"), but acli is logged in to \($0.site)." }
                    ?? lists?.workProblem
                return page
            }
        }
        if let item = allDetails[key]?.item ?? (lists?.work ?? []).first(where: { $0.key == key }) ?? lists?.mentioning.first(where: { $0.key == key }) {
            (page.item, page.title, page.url) = (item, item.summary, item.url)
        }
        (page.comments, page.problem) = (threads[key]?.comments, allDetails[key]?.problem)
        if case .mention = selection, let mention = mentions(of: person?.id).first(where: { $0.id == key }) {
            (page.focus, page.url) = (mention.newest.id, mention.url)
        }
        return page
    }

    /// Whether the key means this work item for the login. False until Tug knows who is logged in.
    private func isOnThisSite(_ selection: Selection) -> Bool {
        guard let login else { return false }
        guard case .reminder(_, let subject) = selection else { return true }
        return subject.jira?.site == login.site.lowercased()
    }

    /// Whether a comment mentions the shown person.
    public func isMention(_ comment: Tracker.Comment) -> Bool {
        (person?.id ?? me?.id).map(comment.mentions.contains) ?? false
    }

    /// The window calls `readItem` when something is selected, and again whenever this changes.
    public var itemTrigger: ItemTrigger { ItemTrigger(selection: selection, round: round, login: login) }

    /// Reads the selected work item and its comments, if they are missing or old. When the person stays on a mention of them, it becomes read.
    public func readItem(after wait: @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }) async {
        guard let selection else { return }
        if !isSelectionSeen {
            await wait(Self.timeUntilSelected)
            guard !Task.isCancelled else { return }
            // A mention that comes later to the same row is new: the person may not be looking any more.
            isSelectionSeen = true
            // On a row of someone else, the person looks at the mention of the other one.
            if person == nil, case .mention(let key) = selection { setRead(true, key) }
        }

        let key = selection.key
        guard isOnThisSite(selection), setupProblem == nil, isOld(allDetails[key]?.read, after: Self.timeUntilItemIsOld) else { return }
        let stamp = Stamp(at: now(), round: round)
        async let thread = attempt { [comments] () async throws(Tracker.Error) in
            try await comments.list(on: key, limit: Self.mostComments)
        }
        do throws(Tracker.Error) {
            let items = try await ofThisLogin { [workItems] () async throws(Tracker.Error) in [try await workItems.get(key)] }
            allDetails[key, default: Details()].item = items.first
            let found = await thread
            if Task.isCancelled { throw .cancelled }
            threads[key] = Thread(comments: try found.get(), checkedAt: stamp.at)
            allDetails[key]?.problem = nil
            allDetails[key]?.read = stamp
        } catch {
            if error != .cancelled { allDetails[key, default: Details()].problem = words(for: error) }
        }
    }

    // MARK: What is new

    /// Only mine can be new: what someone else has read, nobody knows.
    public func isNew(_ mention: JiraMention) -> Bool { person == nil && isUnread(mention) }

    /// Of my mentions, whoever shows.
    public var newCount: Int { mentions(of: nil).count(where: isUnread) }

    private func isUnread(_ mention: JiraMention) -> Bool { saved?.marks.isNew(mention) == true }

    /// Marks my mentions on a work item.
    public func setRead(_ isRead: Bool, _ key: Tracker.WorkItemKey) {
        mark(mentions(of: nil).filter { $0.id == key }, isRead: isRead)
    }

    public func markAllAsRead() { mark(mentions(of: nil).filter(isUnread), isRead: true) }

    private func mark(_ mentions: [JiraMention], isRead: Bool) {
        for mention in mentions { saved?.marks.set(isRead: isRead, mention, at: now()) }
        save()
    }

    /// For when the person opens a work item in the browser or from a reminder. My mentions from before then count as read, also those that
    /// Tug has yet to read.
    public func markAsOpened(_ item: ReminderSubject.Jira) {
        opened[item] = now()
        saveOpened()
    }

    private func saveOpened() {
        for (item, time) in opened where item.site == login?.site.lowercased() {
            saved?.marks.open(item.key, at: time)
            opened[item] = nil
        }
        save()
    }

    // MARK: The person

    /// Those with open work in my projects, those that I chose, and the one who shows, from A to Z.
    public var people: [JiraPerson] {
        (teammates + (saved?.chosen ?? []) + [person].compactMap(\.self)).oneOfEach.fromAToZ(\.self).filter { $0.id != me?.id }
    }

    /// Nil: the one who is logged in.
    public func show(_ person: JiraPerson?) {
        self.person = person?.id == me?.id ? nil : person
        selection = nil
    }

    /// Shows the work item of a reminder, also when it is in none of my lists.
    public func show(_ subject: ReminderSubject) {
        guard let item = subject.jira, let key = Tracker.WorkItemKey(item.key) else { return }
        person = nil
        selection = .reminder(key, subject)
        markAsOpened(item)
    }

    /// Those with this full name or email address who have work, or else who reported some: Jira can't list people.
    public func find(_ text: String) async -> Found {
        guard text.contains(where: { !$0.isWhitespace }) else { return .nobody(reason: nil) }
        var reason: String?
        for (role, person) in [(JiraQuery.Role.assignee, \Tracker.WorkItem.assignee), (.reporter, \.reporter)] {
            do throws(Tracker.Error) {
                let items = try await search(JiraQuery.items(whose: role, is: text))
                let people = items.compactMap { item in item[keyPath: person].map { FoundPerson(person: JiraPerson($0), item: item) } }
                if !people.isEmpty { return .people(people.oneOfEach.fromAToZ(\.person)) }
            } catch {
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
        guard !isReading, loginState == .idle, setupProblem != nil || isOld(lists?.read) else { return }
        round += 1
    }

    /// For when the window closes. The next time, it opens on me, with everything read again.
    public func leave() {
        show(nil)
        wantsTeammates = true
        round += 1
    }

    /// Reads what shows, and starts a new round when it is old. That changes `readTrigger`, so the window calls this again.
    public func keepFresh(wait: @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }) async {
        await read()
        guard setupProblem == nil, !Task.isCancelled else { return }
        let age = isOld(lists?.read) ? nil : readAt.map { now().timeIntervalSince($0) }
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

    private func isOld(_ stamp: Stamp?, after time: TimeInterval = timeUntilOld) -> Bool {
        guard let stamp else { return true }
        return stamp.round < round || now().timeIntervalSince(stamp.at) >= time
    }

    private func readWhatShows() async {
        guard setupProblem != nil || isOld(lists?.read) else { return }
        let stamp = Stamp(at: now(), round: round)
        // Without `acli` or a login, the rest would only fail too.
        guard await readLogin() else { return }

        // Whose it is can change while Jira answers.
        let shown = person?.id
        async let hasWork = readWork(of: shown)
        let hasMentions = await readMentions(of: shown)
        guard await hasWork, hasMentions else { return }
        allLists[shown]?.read = stamp
        await readTeammates()
    }

    /// An answer that comes after the reading was cancelled doesn't count.
    private func ask<Value: Sendable>(
        _ work: @Sendable () async throws(Tracker.Error) -> Value
    ) async throws(Tracker.Error) -> Value {
        let result = await attempt(work)
        if Task.isCancelled { throw .cancelled }
        return try result.get()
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

    /// What was read before stays.
    private func note(_ error: Tracker.Error, as problem: WritableKeyPath<Lists, String?>, of person: Tracker.User.ID?) {
        if error != .cancelled { allLists[person, default: Lists()][keyPath: problem] = words(for: error) }
    }

    /// Returns false when nothing can be read.
    private func readLogin() async -> Bool {
        do throws(Tracker.Error) {
            if let login = try await ask({ [account] () async throws(Tracker.Error) in try await account.currentLogin() }) {
                use(login)
                return true
            }
            setupProblem = .loggedOut
        } catch {
            note(error, as: \.workProblem, of: person?.id)
        }
        return false
    }

    /// Another login doesn't see the same, and on its site the same key can be something else.
    private func use(_ login: Tracker.Login) {
        setupProblem = nil
        guard login != self.login else { return }
        self.login = login
        (allLists, threads, allDetails) = ([:], [:], [:])
        (teammates, wantsTeammates) = ([], true)
        (me, person) = (nil, nil)
        switch selection {
        // The person may have changed the login to see it.
        case .reminder: break
        case .mention, .work, nil: selection = nil
        }
        let data = defaults.data(forKey: Self.key(of: login))
        saved = data.flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved(marks: MentionMarks(since: now()))
        saveOpened()
    }

    private static func key(of login: Tracker.Login) -> String { "jira \(login.id)" }

    private func save() {
        guard let login else { return }
        saved?.marks.forget(before: cutoff)
        defaults.set(try? JSONEncoder().encode(saved), forKey: Self.key(of: login))
    }

    private func search(_ query: String) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await ofThisLogin { [workItems] () async throws(Tracker.Error) in
            try await workItems.search(matching: query, limit: Self.mostWorkItems)
        }
    }

    /// `acli` has one login in use for the whole Mac, and the person can change it in Terminal at any time.
    private func ofThisLogin(
        _ work: @Sendable () async throws(Tracker.Error) -> [Tracker.WorkItem]
    ) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        let items = try await ask(work)
        let sites = items.compactMap { $0.url.host()?.lowercased() }
        if let login, let other = sites.first(where: { $0 != login.site.lowercased() }) { throw Self.isOn(other) }
        return items
    }

    private static func isOn(_ site: String) -> Tracker.Error { .failed("acli is logged in to \(site) now") }

    /// The comments as they are now, for an action. A comment doesn't say its site. So this throws when `acli` is logged in to another one
    /// than that of the work item.
    public func freshComments(of item: Tracker.WorkItem) async throws(Tracker.Error) -> [Tracker.Comment] {
        async let found = attempt { [comments] () async throws(Tracker.Error) in
            try await comments.list(on: item.key, limit: Self.mostComments)
        }
        guard let login = try await account.currentLogin() else { throw .loggedOut }
        guard login.site.lowercased() == item.url.host()?.lowercased() else { throw Self.isOn(login.site) }
        return try await found.get()
    }

    private func readWork(of person: Tracker.User.ID?) async -> Bool {
        do throws(Tracker.Error) {
            let items = if let person {
                try await search(JiraQuery.work(of: person))
            } else {
                try await ofThisLogin { [workItems] () async throws(Tracker.Error) in
                    try await workItems.assignedToMe(limit: Self.mostWorkItems)
                }
            }
            allLists[person, default: Lists()].work = items
            allLists[person]?.workProblem = nil
            return true
        } catch {
            note(error, as: \.workProblem, of: person)
            return false
        }
    }

    private func readMentions(of person: Tracker.User.ID?) async -> Bool {
        do throws(Tracker.Error) {
            guard let id = try await id(of: person) else {
                // Trying again in a minute wouldn't change it. So this is no failure.
                allLists[person, default: Lists()].mentionsProblem = """
                Jira doesn’t say who you are until you created a work item or have one, so Tug can’t look for your mentions.
                """
                return true
            }
            let start = now()
            let items = try await ofThisLogin { [workItems] () async throws(Tracker.Error) in
                try await workItems.search(mentioning: id, limit: Self.mostWorkItems)
            }
            allLists[person, default: Lists()].mentioning = items
            let unreadable = try await readComments(on: changed(items.map(\.key), until: start), at: start)
            allLists[person]?.unreadable = unreadable
            allLists[person]?.hasMentions = true
            allLists[person]?.mentionsProblem = nil
            return true
        } catch {
            note(error, as: \.mentionsProblem, of: person)
            return false
        }
    }

    /// Those whose comments Tug has to read: they changed since it did that, or while a mention shows when it never did.
    private func changed(_ keys: [Tracker.WorkItemKey], until start: Date) async throws(Tracker.Error) -> [Tracker.WorkItemKey] {
        guard !keys.isEmpty else { return [] }
        let (known, unknown) = (keys.filter { threads[$0] != nil }, keys.filter { threads[$0] == nil })
        let checkedAt = known.compactMap { threads[$0]?.checkedAt }.min() ?? start
        let minutes = Int((max(0, start.timeIntervalSince(checkedAt)) / 60).rounded(.up)) + Self.minutesToSpare
        let changed = try await search(JiraQuery.changed(unknown: unknown, known: known, minutes: minutes)).map(\.key)
        for key in Set(keys).subtracting(changed) { threads[key, default: Thread(checkedAt: start)].checkedAt = start }
        return changed
    }

    /// Returns what couldn't be read. It keeps its old time, so the next reading tries it again.
    private func readComments(on keys: [Tracker.WorkItemKey], at start: Date) async throws(Tracker.Error) -> Unreadable? {
        var left = keys.count
        var problem: Tracker.Error?
        await readParts(keys, atOnce: Self.mostAtOnce) { [comments] key async throws(Tracker.Error) in
            try await comments.list(on: key, limit: Self.mostComments)
        } take: { key, result in
            switch result {
            case .success(let found):
                threads[key] = Thread(comments: found, checkedAt: start)
                left -= 1
            case .failure(let error):
                if problem?.isSetupProblem != true { problem = error }
            }
            return problem?.isSetupProblem != true
        }
        if Task.isCancelled { throw .cancelled }
        if let problem, problem.isSetupProblem { throw problem }
        return problem.map { Unreadable(count: left, reason: $0.message) }
    }

    /// Jira is asked who I am until it says so.
    private func id(of person: Tracker.User.ID?) async throws(Tracker.Error) -> Tracker.User.ID? {
        if let person { return person }
        if me == nil {
            me = try await ask { [account] () async throws(Tracker.Error) in try await account.currentUser() }.map(JiraPerson.init)
        }
        return me?.id
    }

    /// Only the menu needs them, so nothing says when they can't be read. The next reading tries again.
    private func readTeammates() async {
        guard wantsTeammates, let work = allLists[nil]?.work else { return }
        let projects = Set((work.map(\.key) + mentions(of: nil).map(\.id)).map(\.project))
        do throws(Tracker.Error) {
            let items = projects.isEmpty ? [] : try await search(JiraQuery.others(in: projects))
            teammates = Array(items.compactMap { $0.assignee.map(JiraPerson.init) }.oneOfEach.prefix(Self.mostTeammates))
            wantsTeammates = false
        } catch {
            _ = words(for: error)
        }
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

extension Tracker.WorkItem {
    /// What a note made from it starts with.
    public var noteText: String { "\(key) \(summary)\n\(url.absoluteString)" }
}

extension Array where Element: Identifiable, Element.ID == Tracker.User.ID {
    /// The first of each account.
    fileprivate var oneOfEach: [Element] {
        var seen: Set<Tracker.User.ID> = []
        return filter { seen.insert($0.id).inserted }
    }

    /// In the order of the Finder. At the same name, the account decides, so that nobody ever jumps.
    fileprivate func fromAToZ(_ person: (Element) -> JiraPerson) -> [Element] {
        sorted { a, b in
            let order = person(a).name.localizedStandardCompare(person(b).name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
    }
}

extension ReminderSubject {
    public init(_ item: Tracker.WorkItem) { self.init(jira: Jira(item), title: item.summary, url: item.url) }

    public static func id(ofJira item: Tracker.WorkItem) -> ID { id(ofJira: Jira(item)) }
}

extension ReminderSubject.Jira {
    public init(_ item: Tracker.WorkItem) { self.init(site: item.url.host() ?? "", key: item.key.description) }
}
