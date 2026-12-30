import Foundation
import VersionedFolder

/// The notes of a Tug from before there was a folder for everything: `~/Library/Application Support/Tug/Notes`.
struct OldNotes: Sendable {
    let folder: URL
    let trash: @Sendable (URL) throws -> Void

    var areThere: Bool { FileManager.default.fileExists(atPath: folder.path) }

    /// Copies them, and only then takes the old folder away. So after a crash or a full disk, everything is still there, and the next start
    /// copies again what is missing, and what was changed since then.
    func move(to new: VersionedFolder) async throws {
        guard areThere else { return }
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
            // What is no note goes to the Trash with the old folder.
            guard let id = UUID(uuidString: name) else { continue }
            let note = folder.appending(path: name, directoryHint: .isDirectory), path = "Notes/\(id.uuidString)"
            let files = try files(of: note)
            guard files.contains("note.json") else { continue }
            // Its `note.json` comes last. So a note that has one is complete.
            if let copy = try await new.url(of: "\(path)/note.json") {
                guard try await isLater(note, with: files, than: copy, at: path, in: new) else { continue }
                try await new.remove(path)
            }
            for file in files.filter({ $0 != "note.json" }) + ["note.json"] {
                let source = note.appending(path: file, directoryHint: .notDirectory)
                do { try await new.copy(source, to: "\(path)/\(file)", largeOver: FolderStorage.large) } catch {
                    throw DataFolder.Problem.failed("\((source.path as NSString).abbreviatingWithTildeInPath)\n\(error.text)")
                }
            }
        }
        do { try trash(folder) } catch {
            // Under its old name, the next start would copy it again, with the notes that are deleted by then.
            let other = "Notes (moved \(UUID().uuidString.prefix(8)))"
            try FileManager.default.moveItem(at: folder, to: folder.deletingLastPathComponent().appending(path: other))
        }
    }

    /// Its folder, and the one of its attachments, can be links: someone moved them to another disk.
    private func files(of note: URL) throws -> [String] {
        let attachments = note.appending(path: "attachments").resolvingSymlinksInPath()
        var paths = Set(try FileManager.default.subpathsOfDirectory(atPath: note.resolvingSymlinksInPath().path))
        if (try? attachments.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            paths.formUnion(try FileManager.default.subpathsOfDirectory(atPath: attachments.path).map { "attachments/\($0)" })
        }
        return paths.filter { isFile(note.appending(path: $0)) }.sorted()
    }

    /// Not a link that leads to nothing, or to a folder. It stays behind, because it must not keep Tug closed for good.
    private func isFile(_ item: URL) -> Bool {
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: item.path, isDirectory: &isFolder) { return !isFolder.boolValue }
        // Any other file that isn't there can't be reached. Copying it says why.
        return (try? FileManager.default.destinationOfSymbolicLink(atPath: item.path)) == nil
    }

    /// Whether someone changed a note after it was copied, in an older Tug or in an app that opened an attachment. A copy keeps the time of its
    /// file.
    private func isLater(_ note: URL, with files: [String], than copy: URL, at path: String, in new: VersionedFolder) async throws -> Bool {
        let text = try time(of: note.appending(path: "note.json")), copied = try time(of: copy)
        guard text == copied else { return text > copied }
        for file in files {
            if let copy = try await new.url(of: "\(path)/\(file)"), try time(of: note.appending(path: file)) > time(of: copy) { return true }
        }
        return false
    }

    private func time(of file: URL) throws -> Date {
        try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
    }
}
