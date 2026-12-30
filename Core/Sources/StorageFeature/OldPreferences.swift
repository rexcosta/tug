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
