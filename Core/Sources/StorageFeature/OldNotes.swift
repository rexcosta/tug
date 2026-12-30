import Foundation
import VersionedFolder

/// The notes of a Tug from before there was a folder for everything: `~/Library/Application Support/Tug/Notes`.
struct OldNotes: Sendable {
    let folder: URL
    let trash: @Sendable (URL) throws -> Void

    var areThere: Bool { FileManager.default.fileExists(atPath: folder.path) }

    /// Copies them, and only then takes the old folder away. So after a crash or a full disk, everything is still there, and the next start
    /// copies again what is missing.
    func move(to new: VersionedFolder) async throws {
        guard areThere else { return }
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
            // What is no note goes to the Trash with the old folder.
            guard let id = UUID(uuidString: name) else { continue }
            let note = folder.appending(path: name, directoryHint: .isDirectory), path = "Notes/\(id.uuidString)"
            let files = try FileManager.default.subpathsOfDirectory(atPath: note.path).sorted()
            // Its `note.json` comes last. So a note that has one is complete.
            guard files.contains("note.json"), try await new.read("\(path)/note.json") == nil else { continue }
            for file in files.filter({ $0 != "note.json" }) + ["note.json"] {
                let source = note.appending(path: file, directoryHint: .notDirectory)
                var isFolder: ObjCBool = false
                // A link that leads to nothing, or to a folder, has nothing to lose. It must not keep Tug closed for good.
                guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isFolder), !isFolder.boolValue else { continue }
                do { try await new.copy(source, to: "\(path)/\(file)", largeOver: FolderStorage.large) } catch {
                    throw DataFolder.Problem.failed("\((source.path as NSString).abbreviatingWithTildeInPath)\n\(error.text)")
                }
            }
        }
        do { try trash(folder) } catch {
            // Under its old name, the next start would copy it again, with the notes that are deleted by then.
            try FileManager.default.moveItem(at: folder, to: folder.deletingLastPathComponent().appending(path: "Notes (moved \(UUID().uuidString.prefix(8)))"))
        }
    }
}
