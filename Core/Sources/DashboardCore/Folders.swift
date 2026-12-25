import Foundation
import GHWrapper
import Observation

/// What an action needs a folder for.
public enum ActionFolder: Hashable, Sendable {
    /// The person's own copy of a repository.
    case repository(owner: String, name: String, url: URL)
    /// One for all news items, because they have no repository.
    case news
    /// One for each project in Jira, because a project mostly has code of its own.
    case jira(site: String, project: String)
}

/// The folders where actions open Terminal: the person's own copy of each repository, one for news, and one for each Jira project.
@MainActor @Observable
public final class FolderLinks {
    private enum Key {
        static let links = "actionFolders"
        static let last = "lastActionFolder"
    }

    /// Folder paths by "owner/repo" in lower case, because GitHub ignores the case of names, by "news", and by "jira:site/project".
    private var links: [String: String]
    /// The folder linked last.
    private var last: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let folderExists: (String) -> Bool

    public init(
        defaults: UserDefaults = .standard,
        folderExists: @escaping (String) -> Bool = { path in
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
        }
    ) {
        self.defaults = defaults
        self.folderExists = folderExists
        links = defaults.dictionary(forKey: Key.links) as? [String: String] ?? [:]
        last = defaults.string(forKey: Key.last)
    }

    /// Nil also when the folder was moved or deleted, so that the person is asked again.
    public func folder(for place: ActionFolder) -> URL? {
        guard let path = links[Self.key(place)], folderExists(path) else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    public func link(_ folder: URL, for place: ActionFolder) {
        links[Self.key(place)] = folder.path
        last = folder.path
        save()
    }

    public func forget(_ place: ActionFolder) {
        links[Self.key(place)] = nil
        save()
    }

    /// Where the folder panel opens: next to the folder linked last.
    public var startFolder: URL? {
        last.map { URL(filePath: $0, directoryHint: .isDirectory).deletingLastPathComponent() }
    }

    private static func key(_ place: ActionFolder) -> String {
        switch place {
        case .repository(let owner, let name, _): "\(owner)/\(name)".lowercased()
        case .news: "news"
        case .jira(let site, let project): "jira:\(site)/\(project)".lowercased()
        }
    }

    private func save() {
        defaults.set(links, forKey: Key.links)
        defaults.set(last, forKey: Key.last)
    }
}

/// Whether a folder holds a copy of a repository, as its git remotes tell.
public enum GitRemotes {
    /// What `git remote -v` prints for the folder, or nil when git can't tell.
    public static func read(_ folder: URL, runner: any CommandRunner, git: String) async -> String? {
        guard let result = try? await runner.run(git, ["-C", folder.path, "remote", "-v"], timeout: 10), result.exitCode == 0 else {
            return nil
        }
        return String(decoding: result.stdout, as: UTF8.self)
    }

    /// Whether one of the remotes points to the repository at `repositoryURL`.
    public static func matches(_ remotes: String, repositoryURL: URL) -> Bool {
        guard let wanted = place(of: repositoryURL.absoluteString) else { return false }

        return remotes.split(whereSeparator: \.isNewline).contains { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            return fields.count >= 2 && place(of: String(fields[1])) == wanted
        }
    }

    /// The first `git` on the PATH, then where Homebrew puts it, then the one of macOS.
    public static func locateGit(path: String, isExecutable: (String) -> Bool) -> String {
        let folders = path.split(separator: ":").map(String.init) + ["/opt/homebrew/bin", "/usr/local/bin"]
        return folders.map { "\($0)/git" }.first(where: isExecutable) ?? "/usr/bin/git"
    }

    /// "host/owner/repo" in lower case, from `scheme://[user@]host[:port]/path` or `[user@]host:path`.
    /// Nil for a folder on the disk.
    private static func place(of remote: String) -> String? {
        var host: Substring
        var path: Substring

        if let scheme = remote.range(of: "://") {
            let rest = remote[scheme.upperBound...]
            guard let slash = rest.firstIndex(of: "/") else { return nil }
            host = rest[..<slash]
            path = rest[slash...]
        } else if !remote.hasPrefix("/"), let colon = remote.firstIndex(of: ":") {
            host = remote[..<colon]
            path = remote[remote.index(after: colon)...]
        } else {
            return nil
        }

        if let at = host.lastIndex(of: "@") { host = host[host.index(after: at)...] }
        if let port = host.firstIndex(of: ":") { host = host[..<port] }
        var name = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if name.hasSuffix(".git") { name.removeLast(4) }

        guard !host.isEmpty, !name.isEmpty else { return nil }
        return "\(host)/\(name)".lowercased()
    }
}
