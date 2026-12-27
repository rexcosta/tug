import Foundation
import JiraWrapper
import TestSupport
@testable import JiraFeature

func jiraUser(_ id: String, _ name: String) -> Tracker.User { Tracker.User(id: id, name: name, email: nil) }

extension Tracker.User {
    /// The one who is logged in.
    static let sam = jiraUser("sam-1", "Sam Reed")
    static let ann = jiraUser("ann-1", "Ann Lee")
    static let ben = jiraUser("ben-1", "Ben Ortiz")
    static let mia = jiraUser("mia-1", "Mia Novak")

    var person: JiraPerson { JiraPerson(id: id, name: name) }
}

extension Tracker.Status {
    static let toDo = Self(name: "To Do", category: .toDo)
    static let inProgress = Self(name: "In Progress", category: .inProgress)
    static let inReview = Self(name: "In Review", category: .inProgress)
    static let done = Self(name: "Done", category: .done)
}

func workItem(
    _ key: Tracker.WorkItemKey = "TEAM-431", _ status: Tracker.Status = .toDo, _ summary: String = "Crash when saving a draft offline",
    of assignee: Tracker.User? = .sam, by reporter: Tracker.User? = .ann, description: String? = "The app quits when the network drops.",
    site: String = "mysite.atlassian.net", details: Tracker.WorkItem.Details? = nil
) -> Tracker.WorkItem {
    Tracker.WorkItem(
        key: key, summary: summary, description: description, type: "Bug", status: status, priority: "High", assignee: assignee, reporter: reporter,
        labels: [], url: URL(string: "https://\(site)/browse/\(key)")!, details: details
    )
}

func jiraComment(
    _ id: String, on key: Tracker.WorkItemKey = "TEAM-431", by author: Tracker.User? = .ann, _ time: String, edited: String? = nil,
    mentions: [Tracker.User] = [], _ body: String = "Can you look?"
) -> Tracker.Comment {
    Tracker.Comment(id: id, workItem: key, author: author, body: body, mentions: mentions.map(\.id), createdAt: at(time), updatedAt: at(edited ?? time))
}

/// A small Jira with made-up work items. It understands the queries that Tug writes, and records what it is asked.
final class FakeJira: Tracker.AccountClient, Tracker.WorkItemsClient, Tracker.CommentsClient, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    private var running: [String: Int] = [:]
    private var mostRunning: [String: Int] = [:]

    var now = at("2026-12-24T12:00:00Z")
    var isInstalled = true
    /// Nil: logged out.
    var login: Tracker.Login? = Tracker.Login(site: "mysite.atlassian.net", email: "sam@example.com")
    /// Whose login it is.
    var account = Tracker.User.sam
    /// Who Jira says that is. Nil: nothing in Jira tells.
    var me: Tracker.User? = .sam

    var items = [
        workItem("TEAM-431"),
        workItem("TEAM-412", .inProgress, "Login screen freezes after a failed Face ID", by: .mia),
        workItem("OPS-77", .toDo, "Renew the signing certificate", by: .ben),
        workItem("TEAM-388", .inReview, "Search is slow on large accounts", of: .ann, by: .mia),
        workItem("OPS-80", .toDo, "Move the build to the new runners", of: .ben, by: .ben),
        workItem("TEAM-350", .done, "Avatars flicker while scrolling"),
    ]
    var comments = [
        jiraComment("10", by: .ben, "2026-12-23T11:00:00Z", "It has 14 photos."),
        jiraComment("11", by: .ann, "2026-12-24T11:40:00Z", mentions: [.sam], "@Sam Reed can you look?"),
        jiraComment("20", on: "OPS-77", by: .ben, "2026-12-22T12:00:00Z", mentions: [.sam]),
        jiraComment("21", on: "OPS-77", by: .ben, "2026-12-24T09:00:00Z", mentions: [.sam]),
        jiraComment("30", on: "TEAM-388", by: .mia, "2026-12-23T10:00:00Z", mentions: [.sam]),
        jiraComment("40", on: "TEAM-350", by: .ann, "2026-10-25T12:00:00Z", mentions: [.sam]),
    ]
    /// When a work item changed, other than by a comment.
    var changes: [Tracker.WorkItemKey: Date] = ["TEAM-412": at("2026-12-24T10:00:00Z"), "OPS-80": at("2026-12-20T10:00:00Z")]
    /// Those that Jira knows, besides the ones with work.
    var others: [Tracker.User] = []

    /// By a call or its first word, such as "mentions" or "comments OPS-77".
    var failures: [String: Tracker.Error] = [:]
    /// Runs before each answer, so that a test can hold it.
    var beforeAnswer: @Sendable (String) async -> Void = { _ in }
    /// As when the command is done at the moment that it is cancelled.
    var answersWhenCancelled = false

    /// Every call, such as "work", "mentions sam-1" and "comments TEAM-431".
    var calls: [String] { lock.withLock { recorded } }
    func calls(_ word: String) -> [String] { calls.filter { Self.firstWord(of: $0) == word } }
    func forgetCalls() { lock.withLock { recorded = [] } }
    func mostAtOnce(_ word: String) -> Int { lock.withLock { mostRunning[word] ?? 0 } }

    private static func firstWord(of call: String) -> String { String(call.prefix { $0 != " " }) }

    private func answer<Value>(_ call: String, _ value: () throws(Tracker.Error) -> Value) async throws(Tracker.Error) -> Value {
        let word = Self.firstWord(of: call)
        lock.withLock {
            recorded.append(call)
            running[word, default: 0] += 1
            mostRunning[word] = max(mostRunning[word] ?? 0, running[word] ?? 0)
        }
        defer { lock.withLock { running[word, default: 0] -= 1 } }
        // As it is when Jira is asked, and not when the answer arrives.
        let failure = failures[call] ?? failures[word]
        let result = Result { () throws(Tracker.Error) in try value() }
        await beforeAnswer(call)
        // Like the real one, which stops its command.
        if Task.isCancelled, !answersWhenCancelled { throw .cancelled }
        if !isInstalled { throw .notInstalled }
        if let failure { throw failure }
        return try result.get()
    }

    // MARK: Account

    func isAuthenticated() async throws(Tracker.Error) -> Bool { try await currentLogin() != nil }
    func currentLogin() async throws(Tracker.Error) -> Tracker.Login? { try await answer("login") { login } }
    func currentUser() async throws(Tracker.Error) -> Tracker.User? { try await answer("me") { me } }
    func logIn(site: String?) async throws(Tracker.Error) {
        try await answer("log in \(site ?? "?")") {}
        login = Tracker.Login(site: site ?? "?", email: "sam@example.com")
    }
    func logOut() async throws(Tracker.Error) { throw .notSupported("logOut") }
    func switchTo(_ login: Tracker.Login) async throws(Tracker.Error) { throw .notSupported("switchTo") }

    // MARK: Work items

    func search(matching query: String, limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await answer("search \(query)") { () throws(Tracker.Error) in Array(try found(query).prefix(limit)) }
    }
    func search(mentioning user: Tracker.User.ID, limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await answer("mentions \(user)") {
            let keys = Set(comments.filter { $0.mentions.contains(user) }.map(\.workItem))
            return Array(newestFirst(items.filter { keys.contains($0.key) }).prefix(limit))
        }
    }
    func assignedToMe(limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] {
        try await answer("work") { Array(newestFirst(items.filter { $0.assignee?.id == account.id && $0.status.category != .done }).prefix(limit)) }
    }
    func get(_ key: Tracker.WorkItemKey) async throws(Tracker.Error) -> Tracker.WorkItem {
        try await answer("item \(key)") { () throws(Tracker.Error) in
            guard let item = items.first(where: { $0.key == key }) else { throw .notFound }
            return Tracker.WorkItem(
                key: item.key, summary: item.summary, description: item.description, type: item.type, status: item.status, priority: item.priority,
                assignee: item.assignee, reporter: item.reporter, labels: item.labels, url: item.url,
                details: item.details ?? .init(parent: nil, createdAt: at("2026-12-01T09:00:00Z"), updatedAt: updatedAt(key))
            )
        }
    }

    private func updatedAt(_ key: Tracker.WorkItemKey) -> Date {
        max(changes[key] ?? .distantPast, comments.filter { $0.workItem == key }.map(\.createdAt).max() ?? .distantPast)
    }

    private func newestFirst(_ items: [Tracker.WorkItem]) -> [Tracker.WorkItem] {
        items.enumerated().sorted { (updatedAt($0.element.key), $1.offset) > (updatedAt($1.element.key), $0.offset) }.map(\.element)
    }

    /// Conditions with AND, and groups of them with OR, as `JiraQuery` writes them.
    private func found(_ query: String) throws(Tracker.Error) -> [Tracker.WorkItem] {
        var keys: Set<Tracker.WorkItemKey> = []
        for group in query.components(separatedBy: " ORDER BY ")[0].components(separatedBy: " OR ") {
            var rest = items
            for condition in group.components(separatedBy: " AND ") { rest = try rest.filter(test(condition)) }
            keys.formUnion(rest.map(\.key))
        }
        return newestFirst(items.filter { keys.contains($0.key) })
    }

    private func test(_ condition: String) throws(Tracker.Error) -> (Tracker.WorkItem) -> Bool {
        let values = condition.matches(of: /"((?:[^"\\]|\\.)*)"/).map { String($0.output.1).replacing(/\\(.)/) { String($0.output.1) } }
        if condition.contains("statusCategory != Done") { return { $0.status.category != .done } }
        // `!=` never finds an empty field.
        if condition.contains("assignee != currentUser()") { return { [account] in $0.assignee.map { $0.id != account.id } ?? false } }
        if condition.contains("key in (") { return { values.contains($0.key.description) } }
        if condition.contains("project in (") { return { values.contains($0.key.project) } }
        if condition.contains("updated >= "), let time = values.first?.wholeMatch(of: /-([0-9]+)([dm])/), let amount = Double(time.output.1) {
            let start = now.addingTimeInterval(-amount * (time.output.2 == "d" ? 86_400 : 60))
            return { [self] in updatedAt($0.key) >= start }
        }
        for (field, person) in [("assignee", \Tracker.WorkItem.assignee), ("reporter", \.reporter)] where condition.hasPrefix("\(field) = ") {
            let name = values.first ?? ""
            let known = others + items.flatMap { [$0.assignee, $0.reporter].compactMap { $0 } }
            let ids = Set(known.filter { $0.id == name || $0.name.lowercased() == name.lowercased() }.map(\.id))
            guard !ids.isEmpty else { throw .failed("The value '\(name)' does not exist for the field '\(field)'.") }
            return { $0[keyPath: person].map { ids.contains($0.id) } ?? false }
        }
        throw .failed("Jira doesn't understand: \(condition)")
    }

    // MARK: Comments

    func list(on workItem: Tracker.WorkItemKey, limit: Int) async throws(Tracker.Error) -> [Tracker.Comment] {
        try await answer("comments \(workItem)") { comments.filter { $0.workItem == workItem }.sorted { $0.createdAt < $1.createdAt }.suffix(limit) }
    }

    // MARK: What Tug never does

    func search(filter: Tracker.Filter.ID, limit: Int) async throws(Tracker.Error) -> [Tracker.WorkItem] { throw .notSupported("search(filter:)") }
    func count(matching query: String) async throws(Tracker.Error) -> Int { throw .notSupported("count") }
    func create(
        in project: String, type: String, summary: String, description: String?, assignee: Tracker.Assignee?, labels: [String], parent: Tracker.WorkItemKey?
    ) async throws(Tracker.Error) -> Tracker.WorkItem { throw .notSupported("create") }
    func update(
        _ key: Tracker.WorkItemKey, summary: String?, description: String?, type: String?, labels: [String]?
    ) async throws(Tracker.Error) -> Tracker.WorkItem { throw .notSupported("update") }
    func assign(_ key: Tracker.WorkItemKey, to assignee: Tracker.Assignee) async throws(Tracker.Error) { throw .notSupported("assign") }
    func transition(_ key: Tracker.WorkItemKey, to status: String) async throws(Tracker.Error) { throw .notSupported("transition") }
    func add(to workItem: Tracker.WorkItemKey, body: String) async throws(Tracker.Error) { throw .notSupported("add") }
    func update(_ id: Tracker.Comment.ID, on workItem: Tracker.WorkItemKey, body: String) async throws(Tracker.Error) { throw .notSupported("update") }
    func delete(_ id: Tracker.Comment.ID, on workItem: Tracker.WorkItemKey) async throws(Tracker.Error) { throw .notSupported("delete") }
}
