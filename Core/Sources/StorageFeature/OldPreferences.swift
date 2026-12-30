import Foundation
import Shared

/// What a Tug from before there was a folder for everything kept in its preferences. Each file gets what its feature reads there now.
@MainActor struct OldPreferences {
    private struct File {
        let path: String
        /// What it takes the place of.
        let keys: [String]
        let content: () throws -> any Encodable
    }

    let preferences: UserDefaults

    private var files: [File] {
        [
            File(path: "actions.json", keys: ["actions", "actionFolders", "lastActionFolder"]) {
                try Actions(actions: decoded("actions"), folders: value("actionFolders"), lastFolder: value("lastActionFolder"))
            },
            File(path: "firebase.json", keys: ["firebaseProject", "firebaseApps", "firebasePeriod", "firebaseKind", "firebaseAllowedProjects"]) {
                try Firebase(
                    project: value("firebaseProject"), apps: value("firebaseApps"), period: value("firebasePeriod"), kind: value("firebaseKind"),
                    allowedProjects: value("firebaseAllowedProjects")
                )
            },
            File(path: "github.json", keys: ["selectedOwner", "addedOwners", "pins", "pings"]) {
                try GitHub(owner: value("selectedOwner"), addedOwners: value("addedOwners"), pins: value("pins"), pings: decoded("pings"))
            },
            File(path: "jira.json", keys: keys(after: "jira ")) { ["logins": try byName(after: "jira ") { try decoded($0) as Jira? }] },
            File(path: "news-read.json", keys: keys(after: "newsRead ")) {
                ["read": try byName(after: "newsRead ") { try value($0) as [String]? }]
            },
            File(path: "news.json", keys: ["newsSources"]) { ["sources": try decoded("newsSources") as [NewsSource]?] },
            File(path: "reminders.json", keys: ["reminders"]) { ["reminders": try decoded("reminders") as [Reminder]?] },
        ].filter { $0.keys.contains { preferences.object(forKey: $0) != nil } }
    }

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

    var areThere: Bool { !files.isEmpty }

    /// A file that is there counts more: an older Tug finds nothing in its preferences after the move, and starts anew there.
    func move(to storage: FolderStorage) async {
        var moved: [String] = []
        for file in files where storage.read(file.path) == nil {
            guard let content = try? file.content() else { continue }
            storage.save(content, to: file.path)
            moved += file.keys
        }
        guard !moved.isEmpty, await storage.finish() == nil else { return }
        moved.forEach(preferences.removeObject)
    }

    /// The keys that have a name after this, such as that of a login.
    private func keys(after prefix: String) -> [String] { preferences.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) } }

    private func byName<Value>(after prefix: String, _ value: (String) throws -> Value?) rethrows -> [String: Value] {
        var values: [String: Value] = [:]
        for key in keys(after: prefix) { values[String(key.dropFirst(prefix.count))] = try value(key) }
        return values
    }

    /// Nil when there is none. It throws for one that no Tug saved like this, so that it stays where it is.
    private func value<Value>(_ key: String) throws -> Value? {
        guard let object = preferences.object(forKey: key) else { return nil }
        guard let value = object as? Value else { throw CocoaError(.coderInvalidValue) }
        return value
    }

    private func decoded<Value: Decodable>(_ key: String) throws -> Value? {
        try (value(key) as Data?).map { try JSONDecoder().decode(Value.self, from: $0) }
    }
}
