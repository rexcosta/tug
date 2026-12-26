import Foundation
import Shared

/// Saves notes in one zip file: a folder for each note, named after its title, with its text in a text
/// file, a copy of its `note.json` (so that a later Tug can read it back), and copies of its attachments.
public enum NoteExport {
    public enum Failure: LocalizedError, Equatable {
        case zip(status: Int32)

        public var errorDescription: String? {
            switch self {
            case .zip(let status): "Tug couldn’t make the zip file (ditto ended with status \(status))."
            }
        }
    }

    /// The title of the note and ".zip" for one note; "Tug Notes", the date and ".zip" for several.
    public static func suggestedName(for notes: [Note], on date: Date, calendar: Calendar = .current) -> String {
        if notes.count == 1, let note = notes.first { return fileSafeName(note.title) + ".zip" }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return "Tug Notes \(formatter.string(from: date)).zip"
    }

    /// Writes the notes into one zip file at `destination`, in the order given. It works in temporary
    /// folders and puts the zip in place only at the end, so a failure leaves `destination` as it was.
    /// The folder of the notes is only read.
    public static func export(_ notes: [Note], from notesFolder: URL, to destination: URL) async throws {
        let fileManager = FileManager.default
        let work = fileManager.temporaryDirectory.appending(path: "Tug Export \(UUID().uuidString)", directoryHint: .isDirectory)
        // On the disk of the destination, so that the zip can take its place there.
        let zipFolder = (try? fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)) ?? work
        let zip = zipFolder.appending(path: "Tug Export \(UUID().uuidString).zip", directoryHint: .notDirectory)
        defer {
            try? fileManager.removeItem(at: work)
            if zipFolder != work { try? fileManager.removeItem(at: zipFolder) }
        }

        let content = work.appending(path: "Notes", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: content, withIntermediateDirectories: true)
        var taken: Set<String> = []
        for note in notes {
            let name = uniqueFileName(fileSafeName(note.title), taken: taken)
            taken.insert(name)
            let folder = content.appending(path: name, directoryHint: .isDirectory)
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(note.text.utf8).write(to: folder.appending(path: "\(name).txt", directoryHint: .notDirectory))
            try fileManager.copyItem(
                at: NoteStore.noteFile(of: note.id, in: notesFolder), to: folder.appending(path: "note.json", directoryHint: .notDirectory)
            )
            guard !note.attachments.isEmpty else { continue }

            let attachments = folder.appending(path: "attachments", directoryHint: .isDirectory)
            try fileManager.createDirectory(at: attachments, withIntermediateDirectories: true)
            for attachment in note.attachments {
                try fileManager.copyItem(
                    at: NoteStore.attachmentFile(attachment.fileName, of: note.id, in: notesFolder),
                    to: attachments.appending(path: attachment.fileName, directoryHint: .notDirectory)
                )
            }
        }

        try await ditto(["-c", "-k", "--sequesterRsrc", content.path, zip.path])

        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: zip)
        } else {
            try fileManager.moveItem(at: zip, to: destination)
        }
    }

    /// Runs macOS's `ditto`, which makes the same zip files as the Finder.
    private static func ditto(_ arguments: [String]) async throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
        guard status == 0 else { throw Failure.zip(status: status) }
    }
}
