import DevSweepKit
import Foundation
import Observation

/// Where Tug may look and delete: the project folders of the person, and the tools that they switched on. At first that is
/// nowhere. One permission covers both, looking and deleting.
@MainActor @Observable
public final class CleanupAccess {
    private enum Key {
        static let folders = "cleanupFolders"
        static let tools = "cleanupTools"
    }

    /// In the order in which the person added them.
    public private(set) var folders: [CleanupFolder]
    /// Grows with each change by the person, so that the Cleanup window scans again.
    public private(set) var changes = 0
    /// Those that are on. A newer Tug may have saved some that this one doesn't know. They stay saved.
    private var tools: Set<CleanupTool.ID>

    @ObservationIgnored public let catalog: CleanupCatalog
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let home: String

    public init(
        defaults: UserDefaults = .standard,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        catalog: CleanupCatalog = .builtIn
    ) {
        self.defaults = defaults
        self.home = Self.realPath(home)
        self.catalog = catalog
        folders = (defaults.stringArray(forKey: Key.folders) ?? []).map { CleanupFolder(path: $0) }
        tools = Set(defaults.stringArray(forKey: Key.tools) ?? [])
    }

    /// Whether Tug may look nowhere.
    public var isEmpty: Bool { options == nil }

    // MARK: Tools

    public func isOn(_ tool: CleanupTool.ID) -> Bool { tools.contains(tool) }

    public func set(_ isOn: Bool, _ tool: CleanupTool.ID) {
        if isOn { tools.insert(tool) } else { tools.remove(tool) }
        save()
    }

    // MARK: Folders

    /// False when one of them was refused, because it would allow almost everything. The others are added.
    @discardableResult
    public func add(_ chosen: [URL]) -> Bool {
        let paths = chosen.map(Self.realPath)
        for path in paths where !isRefused(path) && !folders.contains(where: { $0.path == path }) {
            folders.append(CleanupFolder(path: path))
        }
        save()
        return !paths.contains(where: isRefused)
    }

    /// Puts another folder in the place of this one, or the same one again: once the person has chosen it, macOS may let Tug
    /// read it. False when the new one was refused, and then nothing changes.
    @discardableResult
    public func replace(_ folder: CleanupFolder.ID, with chosen: URL) -> Bool {
        let path = Self.realPath(chosen)
        guard !isRefused(path) else { return false }
        // It may already have a place of its own.
        folders.removeAll { $0.path == path && $0.id != folder }
        guard let index = folders.firstIndex(where: { $0.id == folder }) else { return add([chosen]) }
        folders[index] = CleanupFolder(path: path)
        save()
        return true
    }

    public func remove(_ folder: CleanupFolder.ID) {
        folders.removeAll { $0.id == folder }
        save()
    }

    /// The home folder, one that holds it, and the Library. dev-sweep would also skip Documents when it starts at the home
    /// folder, without saying so.
    private func isRefused(_ path: String) -> Bool {
        path == home || path == "\(home)/Library" || home.hasPrefix(path == "/" ? path : "\(path)/")
    }

    /// Follows links and corrects the case of letters, so that the same folder always has the same path.
    private static func realPath(_ url: URL) -> String { url.resolvingSymlinksInPath().path }

    private func save() {
        defaults.set(folders.map(\.path), forKey: Key.folders)
        defaults.set(tools.sorted(), forKey: Key.tools)
        changes += 1
    }

    // MARK: For the store

    /// What dev-sweep may look at now, or nil when that is nothing. It always has both lists, also when one is empty: without a
    /// list, dev-sweep takes its own default folders, or all its rules.
    var options: ScanOptions? {
        let places = catalog.tools.filter { isOn($0.id) }.flatMap(\.places) + (folders.isEmpty ? [] : catalog.projectPlaces)
        guard !places.isEmpty else { return nil }
        return ScanOptions(
            projectRoots: folders.map { URL(filePath: $0.path, directoryHint: .isDirectory) },
            ruleIDs: Set(places.map(\.id))
        )
    }

    /// Whether what an earlier scan found is still allowed.
    func allows(_ finding: Finding) -> Bool {
        guard catalog.projectPlaces.contains(where: { $0.id == finding.rule.id }) else { return isOn(finding.rule.ecosystem.rawValue) }
        return folders.contains { finding.location?.path.hasPrefix("\($0.path)/") == true }
    }

    /// Takes over what a scan says of the folders, and returns the unread folders that aren't among them. This is no change by
    /// the person: otherwise the window would scan for ever.
    func note(_ unread: [UnreadFolder]) -> [CleanupFolder] {
        let unread = unread.map { CleanupFolder(path: $0.url.path, problem: .init($0.reason)) }
        for index in folders.indices {
            folders[index].problem = unread.first { $0.path == folders[index].path }?.problem
        }
        return unread.filter { other in !folders.contains { $0.path == other.path } }
    }
}
