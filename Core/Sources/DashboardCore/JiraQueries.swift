import Foundation

/// A person in Jira. The account ID finds them, because two people can share a name.
public struct JiraPerson: Codable, Hashable, Identifiable, Sendable {
    public var id: Tracker.User.ID
    public var name: String

    public init(id: Tracker.User.ID, name: String) {
        self.id = id
        self.name = name
    }
}

/// What Tug asks Jira, in Jira's query language. Every value is in quotes: a name can hold anything, and the key of a project can be a
/// word of the language.
enum JiraQuery {
    /// What a person is to a work item.
    enum Role: String { case assignee, reporter }

    /// How long a mention shows.
    static let days = 30
    private static let open = "statusCategory != Done"
    private static let newestFirst = " ORDER BY updated DESC"

    static func quoted(_ text: String) -> String {
        "\"\(text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\""))\""
    }

    /// The open work of a person.
    static func work(of person: Tracker.User.ID) -> String {
        "assignee = \(quoted(person)) AND \(open)\(newestFirst)"
    }

    /// Those of `unknown` that changed while a mention shows, and those of `known` that changed in the last `minutes`. One of the lists
    /// must have a key.
    static func changed(unknown: [Tracker.WorkItemKey], known: [Tracker.WorkItemKey], minutes: Int) -> String {
        let parts = [(unknown, "-\(days)d"), (known, "-\(min(minutes, days * 24 * 60))m")]
            .filter { !$0.0.isEmpty }
            .map { keys, time in "(key in (\(list(keys.map(\.description)))) AND updated >= \(quoted(time)))" }
        return parts.joined(separator: " OR ") + newestFirst
    }

    /// The open work of everyone else in these projects.
    static func others(in projects: Set<String>) -> String {
        "project in (\(list(projects.sorted()))) AND \(open) AND assignee != currentUser()\(newestFirst)"
    }

    /// `name`: the full name, the email address or the account ID.
    static func items(whose role: Role, is name: String) -> String {
        "\(role.rawValue) = \(quoted(name.split(whereSeparator: \.isWhitespace).joined(separator: " ")))\(newestFirst)"
    }

    private static func list(_ values: [String]) -> String { values.map(quoted).joined(separator: ", ") }
}

/// The site that the person logs in to.
enum JiraSite {
    /// The host in what they typed or pasted: "mysite.atlassian.net", the address of any of its pages, or only "mysite". Nil when it holds
    /// none, so that `acli` never gets an option or an email address in its place.
    static func host(in text: String) -> String? {
        let address = /(?:https?:\/\/)?([a-z0-9][a-z0-9.-]*)(?::[0-9]+)?(?:[\/?#].*)?/
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let host = text.wholeMatch(of: address)?.output.1 else { return nil }
        return host.contains(".") ? String(host) : "\(host).atlassian.net"
    }
}
