import Foundation

/// What Tug finds where the person wants to keep the data.
enum FolderChoice: Equatable, Sendable {
    /// Tug's folder can be here. It may not be there yet.
    case free(URL)
    /// Data of Tug, and when one of its files was changed last.
    case hasData(URL, id: UUID, changed: Date)
    /// It has a `Data` or a `Large Files` that isn't Tug's.
    case taken(URL)

    /// Only an empty folder is Tug's folder itself, or one that already is, or the usual one, where the captures are. In any other folder,
    /// Tug gets one of its own, so that its files don't mix with those of the person.
    static func look(at chosen: URL, usual: URL, home: URL) throws -> FolderChoice {
        var chosen = chosen
        if chosen.lastPathComponent == "Data", try Marker.id(in: chosen) != nil { chosen.deleteLastPathComponent() }
        try check(chosen, home: home)
        if let found = try data(in: chosen) { return found }
        if try path(of: chosen) == path(of: usual) || names(in: chosen).isEmpty { return try state(of: chosen) }

        for number in 1... {
            let own = chosen.appending(path: number == 1 ? "Tug" : "Tug \(number)", directoryHint: .isDirectory)
            // Such as in Application Support.
            try check(own, home: home)
            if let found = try data(in: own) { return found }
            if path(of: own) == path(of: usual) { return try state(of: own) }
            // For macOS, a folder named "tug" is the same, such as one with the code of Tug.
            if !FileManager.default.fileExists(atPath: own.path) { return .free(own) }
            if FolderMove.isFolder(own), try names(in: own).isEmpty { return .free(own) }
        }
        fatalError("There is always a next number.")
    }

    /// What is in a folder, without what a stopped move left.
    private static func names(in folder: URL) throws -> [String] {
        let left = FolderMove.names.map(FolderMove.unfinished)
        return try FolderMove.names(in: folder).filter { !left.contains($0) }
    }

    /// `home` isn't for the person, and neither is what Tug has inside its folder.
    private static func check(_ folder: URL, home: URL) throws {
        var isTugs = "\(path(of: folder))/".hasPrefix("\(path(of: home))/")
        var part = folder.standardizedFileURL
        while !isTugs, part.pathComponents.count > 1 {
            let above = part.deletingLastPathComponent()
            if FolderMove.names.contains(part.lastPathComponent) { isTugs = try Marker.id(in: above.appending(path: "Data")) != nil }
            part = above
        }
        if isTugs { throw DataFolder.Problem.failed("Tug needs this folder for itself. Choose another one.") }
    }

    private static func data(in folder: URL) throws -> FolderChoice? {
        let data = folder.appending(path: "Data", directoryHint: .isDirectory)
        return try Marker.id(in: data).map { .hasData(folder, id: $0, changed: lastChange(in: data)) }
    }

    private static func state(of folder: URL) throws -> FolderChoice {
        for name in FolderMove.names {
            let item = folder.appending(path: name)
            if FileManager.default.fileExists(atPath: item.path) {
                guard try FolderMove.isEmpty(item) else { return .taken(folder) }
            }
        }
        return .free(folder)
    }

    private static func lastChange(in data: URL) -> Date {
        let files = FileManager.default.enumerator(at: data, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
        var last = Date.distantPast
        while let file = files?.nextObject() as? URL {
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]), values.isRegularFile == true
            else { continue }
            last = max(last, values.contentModificationDate ?? last)
        }
        return last
    }

    static func isSame(_ one: URL, _ other: URL) -> Bool { path(of: one) == path(of: other) }

    /// Whether a folder is inside the data, also when only a link of the data leads there.
    static func isInside(_ folder: URL, dataAt place: URL) -> Bool {
        FolderMove.names.contains { "\(path(of: folder))/".hasPrefix("\(path(of: place.appending(path: $0)))/") }
    }

    /// To compare. Most disks don't tell capitals from small letters. A folder that isn't there yet can be in one that a link leads to.
    private static func path(of url: URL) -> String {
        let url = url.standardizedFileURL
        guard url.pathComponents.count > 1, !FileManager.default.fileExists(atPath: url.path) else { return url.resolvingSymlinksInPath().path.lowercased() }
        return (path(of: url.deletingLastPathComponent()) as NSString).appendingPathComponent(url.lastPathComponent.lowercased())
    }
}
