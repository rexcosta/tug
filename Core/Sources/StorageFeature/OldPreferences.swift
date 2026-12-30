import Foundation
import Shared

/// What a Tug from before there was a folder for everything kept in its preferences. Each file gets what its feature reads there now.
@MainActor struct OldPreferences {
    private struct File {
        let path: String
        let content: (Values) -> any Encodable
    }

    let preferences: UserDefaults

    private let files = [
        File(path: "actions.json") {
            Actions(actions: $0.decoded("actions"), folders: $0.value("actionFolders"), lastFolder: $0.value("lastActionFolder"))
        },
        File(path: "firebase.json") {
            Firebase(
                project: $0.value("firebaseProject"), apps: $0.value("firebaseApps"), period: $0.value("firebasePeriod"),
                kind: $0.value("firebaseKind"), allowedProjects: $0.value("firebaseAllowedProjects")
            )
        },
        File(path: "github.json") {
            GitHub(
                owner: $0.value("selectedOwner"), addedOwners: $0.value("addedOwners"), pins: $0.value("pins"), pings: $0.decoded("pings")
            )
        },
        File(path: "jira.json") { ["logins": $0.all(after: "jira ", $0.decoded) as [String: Jira]] },
        File(path: "news-read.json") { ["read": $0.all(after: "newsRead ", $0.value) as [String: [String]]] },
        File(path: "news.json") { ["sources": $0.decoded("newsSources") as [NewsSource]?] },
        File(path: "reminders.json") { ["reminders": $0.decoded("reminders") as [Reminder]?] },
    ]

    private struct Actions: Encodable {
        let actions: [Action]?
        let folders: [String: String]?
        let lastFolder: String?
    }

    private struct Firebase: Encodable {
        let project: String?
        let apps: [String: String]?
        let period: String?
        let kind: String?
        let allowedProjects: [String]?
    }

    private struct GitHub: Encodable {
        struct Ping: Codable {
            let at: Date
            let isSure: Bool
        }

        let owner: String?
        let addedOwners: [String]?
        let pins: [String: [String]]?
        let pings: [String: Ping]?
    }

    /// For one login.
    private struct Jira: Codable {
        struct Person: Codable {
            let id: String
            let name: String
        }
        struct Marks: Codable {
            struct Mark: Codable {
                let at: Date
                let isRead: Bool
            }

            let since: Date
            let marks: [String: Mark]
            let openedAt: [String: Date]
        }

        let chosen: [Person]
        let marks: Marks
    }

    private struct NewsSource: Codable {
        let feed: String
        let name: String
    }

    /// Reads the values for one file. One that no Tug saved like this is nil too, as it has always been.
    private final class Values {
        /// The keys of what could be read. Only they go away after the move, because nobody could get the others back.
        private(set) var keys: [String] = []
        private let preferences: UserDefaults

        init(_ preferences: UserDefaults) { self.preferences = preferences }

        func value<Value>(_ key: String) -> Value? { read(key) { $0 as? Value } }

        func decoded<Value: Decodable>(_ key: String) -> Value? {
            read(key) { ($0 as? Data).flatMap { try? JSONDecoder().decode(Value.self, from: $0) } }
        }

        /// The values of all keys that have a name after this, such as that of a login, by that name.
        func all<Value>(after prefix: String, _ value: (String) -> Value?) -> [String: Value] {
            var values: [String: Value] = [:]
            for key in preferences.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
                values[String(key.dropFirst(prefix.count))] = value(key)
            }
            return values
        }

        private func read<Value>(_ key: String, _ understand: (Any) -> Value?) -> Value? {
            guard let value = preferences.object(forKey: key).flatMap(understand) else { return nil }
            keys.append(key)
            return value
        }
    }

    /// What goes into a file, and the keys that it comes from. Nil when there is nothing for it.
    private func content(of file: File) -> (value: any Encodable, keys: [String])? {
        let values = Values(preferences), content = file.content(values)
        return values.keys.isEmpty ? nil : (content, values.keys)
    }

    var areThere: Bool { files.contains { content(of: $0) != nil } }

    /// A file that is there counts more: an older Tug finds nothing in its preferences after the move, and starts anew there.
    func move(to storage: FolderStorage) async {
        var moved: [String] = []
        for file in files where storage.read(file.path) == nil {
            guard let content = content(of: file) else { continue }
            storage.save(content.value, to: file.path)
            moved += content.keys
        }
        guard !moved.isEmpty, await storage.finish() == nil else { return }
        moved.forEach(preferences.removeObject)
    }
}
