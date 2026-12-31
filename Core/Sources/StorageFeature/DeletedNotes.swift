import Foundation
import VersionedFolder

/// A note of an older version that isn't there now.
struct DeletedNote: Identifiable, Sendable {
    let id: UUID
    /// Its `note.json`.
    let text: Data
    /// Where its other files are now, by their paths in the folder.
    let files: [String: URL]
}

/// They are in a temporary folder, which goes with this.
final class DeletedNotes: Sendable {
    let notes: [DeletedNote]
    let folder: URL

    fileprivate init(notes: [DeletedNote], folder: URL) { (self.notes, self.folder) = (notes, folder) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    static func file(of id: UUID) -> String { "Notes/\(id.uuidString)/note.json" }

    /// The start of the name, which is different for each folder of data. Only one Tug at a time can have that folder.
    static func folderName(for places: FolderStorage.Places) -> String {
        "Tug older version \(places.history?.deletingPathExtension().lastPathComponent ?? "") "
    }

    /// Those that a Tug left behind when it was stopped.
    static func removeOld(of places: FolderStorage.Places) throws {
        let parent = FileManager.default.temporaryDirectory, start = folderName(for: places)
        for name in try FileManager.default.contentsOfDirectory(atPath: parent.path) where name.hasPrefix(start) {
            try FileManager.default.removeItem(at: parent.appending(path: name))
        }
    }

    /// Goes back in a copy of the history. So the person's folder and its history stay as they are.
    static func find(in version: VersionedFolder.Version.ID, of places: FolderStorage.Places, without there: Set<String>) async throws -> DeletedNotes {
        guard let history = places.history else { throw VersionedFolder.Problem.failed("There are no older versions.") }
        let folder = FileManager.default.temporaryDirectory.appending(path: folderName(for: places) + UUID().uuidString, directoryHint: .isDirectory)
        do {
            let copy = folder.appending(path: "History.git", directoryHint: .isDirectory)
            try await onDisk {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: history, to: copy)
            }
            var settings = VersionedFolder.Settings(history: copy, author: "Tug") { _, _ in "Copy" }
            // The real one, because the files in it aren't copied. Going back only reads it.
            settings.largeFiles = places.largeFiles
            settings.trash = { [name = folder.lastPathComponent] item in
                guard item.pathComponents.contains(name) else { throw CocoaError(.fileWriteNoPermission) }
                try FileManager.default.removeItem(at: item)
            }
            let scratch = try await VersionedFolder.create(folder.appending(path: "Data", directoryHint: .isDirectory), settings: settings)
            do {
                let notes = try await notes(of: version, in: scratch, foundIn: folder.appending(path: "Found"), largeFiles: places.largeFiles, without: there)
                await scratch.close()
                return DeletedNotes(notes: notes, folder: folder)
            } catch {
                await scratch.close()
                throw error
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// Those of the version, and of the one before it: "1 note deleted" is the name of the version that doesn't have the note anymore.
    private static func notes(
        of version: VersionedFolder.Version.ID, in scratch: VersionedFolder, foundIn found: URL, largeFiles: URL, without there: Set<String>
    ) async throws -> [DeletedNote] {
        let versions = try await scratch.versions()
        guard let start = versions.firstIndex(where: { $0.id == version }) else {
            throw await scratch.historyProblem.map(VersionedFolder.Problem.history) ?? .failed("This version isn’t there anymore.")
        }
        var notes: [DeletedNote] = []
        for version in versions[start...].prefix(2) {
            try await scratch.goBack(to: version)
            let all = try await scratch.files()
            for path in all where !there.contains(path) {
                guard let id = path.wholeMatch(of: /Notes\/([^\/]+)\/note\.json/).flatMap({ UUID(uuidString: String($0.1)) }), path == file(of: id),
                    !notes.contains(where: { $0.id == id }), let text = try await scratch.read(path)
                else { continue }
                var files: [String: URL] = [:]
                for other in all where other != path && other.hasPrefix("Notes/\(id.uuidString)/") {
                    guard let file = try await scratch.url(of: other) else { continue }
                    files[other] = file
                    guard !file.path.hasPrefix(largeFiles.path) else { continue }
                    // The next version takes the place of this one.
                    let new = found.appending(path: other, directoryHint: .notDirectory)
                    try await onDisk {
                        try FileManager.default.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try FileManager.default.copyItem(at: file, to: new)
                    }
                    files[other] = new
                }
                notes.append(DeletedNote(id: id, text: text, files: files))
            }
        }
        return notes
    }
}
