import CryptoKit
import Foundation

/// Copies the data to another folder. In the new place, it never takes away anything but empty folders. The original stays until the copy is in
/// use, and goes to the Trash only when nobody has changed it.
struct FolderMove: Sendable {
    static let names = ["Data", "Large Files"]
    /// What a copy is called until it is complete.
    static func unfinished(_ name: String) -> String { "\(name) (moving)" }

    /// The new place has something else under one of the names.
    struct Taken: Error {}

    let trash: @Sendable (URL) throws -> Void
    var copyItem: @Sendable (URL, URL) throws -> Void = { try FileManager.default.copyItem(at: $0, to: $1) }

    // MARK: The new place

    /// Whether everything that the new place has under Tug's names is a copy of the original, such as after a move that stopped.
    func isCopy(_ new: URL, of old: URL) throws -> Bool {
        var hasData = false
        for name in Self.names {
            let (original, copy) = (old.appending(path: name), new.appending(path: name))
            if try !Self.isThere(copy) || Self.isEmpty(copy) { continue }
            if try Self.isThere(original) {
                guard try Self.isSame(original, copy) || Self.isEqual(original, copy) else { return false }
                if name == "Data" { hasData = true }
            } else if !hasData { return false }
        }
        return true
    }

    /// Copies what the new place doesn't have yet. All is copied and compared before anything gets its name. `Data` comes last, so one that is
    /// there has its large files.
    func copy(from old: URL, to new: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: new, withIntermediateDirectories: true)
        var names: [String] = []
        for name in Self.names where try Self.isThere(old.appending(path: name)) {
            let (original, place) = (old.appending(path: name), new.appending(path: name))
            if try !Self.isThere(place) || Self.isEmpty(place) { names.append(name); continue }
            if try Self.isSame(original, place) {
                if try Self.isLink(original) { continue }
                throw DataFolder.Problem.failed("“\(name)” in this folder leads to the place where Tug has its data now. Choose another folder.")
            }
            guard try Self.isEqual(original, place) else { throw Taken() }
        }
        func unfinished(_ name: String) -> URL { new.appending(path: Self.unfinished(name)) }
        func removeUnfinished(_ name: String) throws { if try Self.isThere(unfinished(name)) { try files.removeItem(at: unfinished(name)) } }
        do {
            for name in names {
                try removeUnfinished(name)
                // A link leads to the data, and its copy would too.
                let original = old.appending(path: name).resolvingSymlinksInPath()
                try copyItem(original, unfinished(name))
                guard try Self.isEqual(original, unfinished(name)) else {
                    throw DataFolder.Problem.failed("The copy of “\(name)” is different from the original. Your data is still in its old place.")
                }
            }
            for name in names.reversed() {
                let place = new.appending(path: name)
                // Files can have come there during the copy.
                try Self.removeEmpty(place)
                try files.moveItem(at: unfinished(name), to: place)
            }
        } catch {
            for name in names { try? removeUnfinished(name) }
            throw error
        }
    }

    /// What a move left in the new place when Tug was stopped. The folder goes too when nothing else is in it.
    static func removeUnfinished(in new: URL) throws {
        for name in names.map(unfinished) where try isThere(new.appending(path: name)) {
            try FileManager.default.removeItem(at: new.appending(path: name))
        }
        if try isEmpty(new) { try removeEmpty(new) }
    }

    // MARK: The original

    /// What the original is now, to see later whether someone has changed it: the names, sizes and times of its files.
    func state(of old: URL) throws -> [String: String] {
        var states: [String: String] = [:]
        for name in Self.names where try Self.isThere(old.appending(path: name)) {
            let folder = old.appending(path: name).resolvingSymlinksInPath()
            var hash = SHA256()
            for path in try Self.items(in: folder) {
                let values = try FileManager.default.attributesOfItem(atPath: folder.appending(path: path).path)
                let isFolder = values[.type] as? FileAttributeType == .typeDirectory
                let time = (values[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
                hash.update(data: Data((isFolder ? "\(path)/\0" : "\(path)\0\(values[.size] ?? 0)\0\(time)\0").utf8))
            }
            states[name] = hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
        return states
    }

    /// Puts the original in the Trash, unless someone has changed it, such as an older Tug. `Data` goes last: without it, the rest would stay
    /// for good.
    func discard(_ old: URL, state: [String: String], usedAt new: URL) throws {
        let now = try self.state(of: old)
        guard now.allSatisfy({ state[$0.key] == $0.value }) else { return }
        for name in Self.names.reversed() where now[name] != nil {
            let item = old.appending(path: name)
            // It can be the last one, when someone deleted the new one since.
            guard try Self.isThere(new.appending(path: name)) else { return }
            // Never the folder that the new place leads to.
            if try !Self.isLink(item), try Self.isSame(item, new.appending(path: name)) { return }
            try trash(item)
        }
    }

    // MARK: Files

    /// macOS's own, and at the top the file with which git finds the older versions.
    private static func counts(_ path: String, in folder: URL) -> Bool {
        if path == ".git" { return (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: path).path)[.type]) as? FileAttributeType != .typeRegular }
        return ![".DS_Store", ".localized"].contains((path as NSString).lastPathComponent)
    }

    private static func items(in folder: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { counts($0, in: folder) }.sorted()
    }

    static func isEmpty(_ folder: URL) throws -> Bool {
        guard isFolder(folder) else { return false }
        return try names(in: folder).isEmpty
    }

    /// The names that count. None when the folder isn't there.
    static func names(in folder: URL) throws -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { counts($0, in: folder) }
        } catch CocoaError.fileReadNoSuchFile { return [] }
    }

    static func isFolder(_ item: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: item.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// Also a link that leads to nothing. Throws when nobody can say.
    static func isThere(_ item: URL) throws -> Bool {
        do { _ = try FileManager.default.attributesOfItem(atPath: item.path) } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return false
        }
        return true
    }

    private static func isLink(_ item: URL) throws -> Bool {
        try FileManager.default.attributesOfItem(atPath: item.path)[.type] as? FileAttributeType == .typeSymbolicLink
    }

    static func isDeadLink(_ item: URL) throws -> Bool {
        try isThere(item) && isLink(item) && !FileManager.default.fileExists(atPath: item.path)
    }

    /// Whether both are one folder on the disk, whatever the paths say.
    static func isSame(_ one: URL, _ other: URL) throws -> Bool {
        guard FileManager.default.fileExists(atPath: one.path), FileManager.default.fileExists(atPath: other.path) else { return false }
        let ids = try [one, other].map {
            let values = try FileManager.default.attributesOfItem(atPath: $0.resolvingSymlinksInPath().path)
            return [values[.systemNumber] as? Int, values[.systemFileNumber] as? Int]
        }
        return ids[0] == ids[1]
    }

    private static func isEqual(_ one: URL, _ other: URL) throws -> Bool {
        guard isFolder(one), isFolder(other) else { return false }
        let (one, other) = (one.resolvingSymlinksInPath(), other.resolvingSymlinksInPath())
        let items = try items(in: one)
        guard try items == Self.items(in: other) else { return false }
        return items.allSatisfy {
            let (a, b) = (one.appending(path: $0), other.appending(path: $0))
            return isFolder(a) && isFolder(b) || FileManager.default.contentsEqual(atPath: a.path, andPath: b.path)
        }
    }

    /// Fails when there is something in it, also something that came a moment ago.
    static func removeEmpty(_ folder: URL) throws {
        guard try isThere(folder) else { return }
        guard try !isLink(folder), try isEmpty(folder) else { throw Taken() }
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where !counts(name, in: folder) {
            try FileManager.default.removeItem(at: folder.appending(path: name))
        }
        guard rmdir(folder.path) == 0 else {
            if [ENOTEMPTY, EEXIST, ENOTDIR].contains(errno) { throw Taken() }
            throw CocoaError(.fileWriteNoPermission)
        }
    }
}
