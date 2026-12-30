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
        if "\(path(of: chosen))/".hasPrefix("\(path(of: home))/") {
            throw DataFolder.Problem.failed("Tug needs this folder for itself. Choose another one.")
        }
        if chosen.lastPathComponent == "Data", try Marker.id(in: chosen) != nil { chosen.deleteLastPathComponent() }
        if let found = try data(in: chosen) { return found }
        if try path(of: chosen) == path(of: usual) || names(in: chosen).isEmpty { return try state(of: chosen) }

        for number in 1... {
            let own = chosen.appending(path: number == 1 ? "Tug" : "Tug \(number)", directoryHint: .isDirectory)
            if let found = try data(in: own) { return found }
            if path(of: own) == path(of: usual) { return try state(of: own) }
            // For macOS, a folder named "tug" is the same, such as one with the code of Tug.
            if !FileManager.default.fileExists(atPath: own.path) { return .free(own) }
            if isFolder(own), try names(in: own).isEmpty { return .free(own) }
        }
        fatalError("There is always a next number.")
    }

    /// Whether Tug, or anyone, has files in a folder. macOS's own, git's pointer and what a stopped move left don't count.
    static func names(in folder: URL) throws -> [String] {
        let ours = [".DS_Store", ".localized", ".git"] + FolderMove.names.map(FolderMove.unfinished)
        do { return try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !ours.contains($0) } } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    private static func data(in folder: URL) throws -> FolderChoice? {
        let data = folder.appending(path: "Data", directoryHint: .isDirectory)
        return try Marker.id(in: data).map { .hasData(folder, id: $0, changed: lastChange(in: data)) }
    }

    private static func state(of folder: URL) throws -> FolderChoice {
        for name in FolderMove.names {
            let item = folder.appending(path: name)
            if FileManager.default.fileExists(atPath: item.path) {
                guard isFolder(item), try names(in: item).isEmpty else { return .taken(folder) }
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

    private static func isFolder(_ item: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: item.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// To compare. Most disks don't tell capitals from small letters.
    private static func path(of url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path.lowercased() }
}
