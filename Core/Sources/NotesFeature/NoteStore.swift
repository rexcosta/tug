import Foundation
import Observation
import Shared

/// The person's notes: a folder for each, named by its ID, with its `note.json` and the copies of its
/// attachments. Typing is saved a moment after it stops; everything else at once.
@MainActor @Observable
public final class NoteStore: NoteTaking {
    /// `~/Library/Application Support/Tug/Notes`. Named after Tug, not the bundle ID, so that a new bundle
    /// ID keeps the notes.
    public nonisolated static var defaultFolder: URL {
        URL.applicationSupportDirectory.appending(path: "Tug/Notes", directoryHint: .isDirectory)
    }

    nonisolated static func noteFile(of id: Note.ID, in folder: URL) -> URL {
        folder.appending(path: id.uuidString, directoryHint: .isDirectory).appending(path: "note.json", directoryHint: .notDirectory)
    }

    nonisolated static func attachmentFile(_ fileName: String, of id: Note.ID, in folder: URL) -> URL {
        folder.appending(path: id.uuidString, directoryHint: .isDirectory)
            .appending(path: "attachments", directoryHint: .isDirectory)
            .appending(path: fileName, directoryHint: .notDirectory)
    }

    /// A file that could not be attached, named as the person knows it, and why.
    struct CopyFailure: Equatable, Sendable {
        var fileName: String
        var reason: String

        init(fileName: String, reason: String) {
            self.fileName = fileName
            self.reason = reason
        }
    }

    let folder: URL
    /// The note changed last first.
    private(set) var notes: [Note] = []
    private(set) var selection: Set<Note.ID> = []
    var search = ""
    /// Notes whose `note.json` could not be read. Their folders stay as they are, and Tug never writes them.
    private(set) var unreadableCount = 0
    /// Why the last save or delete failed.
    var saveError: String?
    /// The name of a note that a reminder asked for, and that is gone.
    var notFound: String?
    /// How many groups of files are still being copied into each note. The store keeps it, and not the
    /// view, because the person may select another note while large files copy.
    private(set) var copying: [Note.ID: Int] = [:]
    /// The files that could not be attached to each note, until the window has shown them.
    var copyFailures: [Note.ID: [CopyFailure]] = [:]

    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let saveDelay: Duration
    @ObservationIgnored private let onDelete: (Set<Note.ID>) -> Void
    @ObservationIgnored private let showWindow: () -> Void
    /// The notes with changes that wait for the timer.
    @ObservationIgnored private var unsaved: Set<Note.ID> = []
    @ObservationIgnored private var saveTimer: Task<Void, Never>?
    /// The names that copies still running hold, for each note, so that two drops never pick one name.
    @ObservationIgnored private var reserved: [Note.ID: Set<String>] = [:]

    /// `onDelete` gets the IDs of deleted notes, so that the app can take back their reminders. `showWindow` opens the Notes window.
    public init(
        folder: URL, now: @escaping () -> Date = Date.init, saveDelay: Duration = .seconds(1),
        onDelete: @escaping (Set<Note.ID>) -> Void = { _ in }, showWindow: @escaping () -> Void = {}
    ) {
        self.folder = folder
        self.now = now
        self.saveDelay = saveDelay
        self.onDelete = onDelete
        self.showWindow = showWindow
        load()
    }

    // MARK: What shows

    /// The notes that match the search, the note changed last first.
    var shown: [Note] { notes.filter { $0.matches(search) } }

    public func note(_ id: Note.ID) -> Note? { notes.first { $0.id == id } }

    // MARK: Changes

    /// Makes a note, writes it at once, and selects it. A note with text clears the search, which could hide it.
    @discardableResult
    public func add(text: String = "") -> Note {
        let note = Note(text: text, createdAt: wholeSeconds(now()))
        if !text.isEmpty { search = "" }
        notes.append(note)
        sort()
        write(note)
        select([note.id])
        return note
    }

    public func makeNote(text: String, files: [URL]) {
        let note = add(text: text)
        Task { await addAttachments(files, to: note.id) }
        showWindow()
    }

    /// Changes the text of a note. It is saved after `saveDelay`, or at the next `flush()`.
    func setText(_ text: String, of id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }), notes[index].text != text else { return }
        notes[index].text = text
        notes[index].changedAt = wholeSeconds(now())
        sort()
        unsaved.insert(id)
        saveTimer?.cancel()
        saveTimer = Task { [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Shows a note for its reminder: clears the search, so that the note shows, and selects only it.
    /// For a note that is gone, sets `notFound` to the name the reminder knows.
    public func reveal(_ id: Note.ID, name: String) {
        guard note(id) != nil else {
            notFound = name
            return
        }
        search = ""
        select([id])
    }

    /// Selects these notes, and saves. The empty notes that lose the selection are deleted.
    func select(_ ids: Set<Note.ID>) {
        let left = selection.subtracting(ids)
        selection = ids
        flush()
        deleteEmpty(left)
    }

    /// For when the window closes: saves, and deletes the selected notes that are empty.
    func leave() {
        flush()
        deleteEmpty(selection)
    }

    /// Deletes notes and their folders, then tells `onDelete`.
    func delete(_ ids: Set<Note.ID>) {
        guard !ids.isEmpty else { return }
        notes.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
        unsaved.subtract(ids)
        for id in ids {
            do {
                try FileManager.default.removeItem(at: noteFolder(id))
            } catch CocoaError.fileNoSuchFile {
                // Gone already.
            } catch {
                saveError = error.localizedDescription
            }
        }
        onDelete(ids)
    }

    /// Writes every change that waits. A note that could not be written waits for the next try.
    public func flush() {
        saveTimer?.cancel()
        saveTimer = nil
        unsaved = unsaved.filter { id in note(id).map { !write($0) } ?? false }
    }

    private func deleteEmpty(_ ids: Set<Note.ID>) {
        delete(Set(notes.filter { ids.contains($0.id) && $0.isEmpty }.map(\.id)))
    }

    // MARK: Attachments

    func url(of attachment: NoteAttachment, in id: Note.ID) -> URL {
        Self.attachmentFile(attachment.fileName, of: id, in: folder)
    }

    /// Copies files into the note, off the main thread and in the order given, and saves the note after
    /// each copy. Folders are refused. Returns the files that could not be added, with the reason, and
    /// keeps them in `copyFailures` too. `copying` counts the call while it runs.
    @discardableResult
    func addAttachments(_ files: [URL], to id: Note.ID) async -> [CopyFailure] {
        guard note(id) != nil else {
            return files.map { CopyFailure(fileName: $0.lastPathComponent, reason: "The note was deleted.") }
        }
        copying[id, default: 0] += 1

        // Every name is taken before the first copy starts. A file that a cut-short copy left in the
        // folder, which note.json doesn't list, holds its name too.
        let leftInFolder = (try? FileManager.default.contentsOfDirectory(atPath: attachmentsFolder(id).path)) ?? []
        var failures: [CopyFailure] = []
        var copies: [(source: URL, name: String)] = []
        for file in files {
            if (try? file.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                failures.append(CopyFailure(fileName: file.lastPathComponent, reason: "Folders can’t be attached."))
                continue
            }
            let taken = Set(note(id)?.attachments.map(\.fileName) ?? []).union(reserved[id, default: []]).union(leftInFolder)
            let name = uniqueFileName(file.lastPathComponent, taken: taken)
            reserved[id, default: []].insert(name)
            copies.append((file, name))
        }

        for (source, name) in copies {
            let destination = Self.attachmentFile(name, of: id, in: folder)
            let copied = await Task.detached { () -> Result<Int64, any Error> in
                do {
                    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try FileManager.default.copyItem(at: source, to: destination)
                    return .success(Int64(try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0))
                } catch {
                    return .failure(error)
                }
            }.value
            reserved[id]?.remove(name)

            switch copied {
            case .success(let size):
                guard let index = notes.firstIndex(where: { $0.id == id }) else {
                    // Deleted while the file was copied: the copy must not bring its folder back.
                    try? FileManager.default.removeItem(at: noteFolder(id))
                    failures.append(CopyFailure(fileName: source.lastPathComponent, reason: "The note was deleted."))
                    continue
                }
                let time = wholeSeconds(now())
                notes[index].attachments.append(NoteAttachment(fileName: name, size: size, addedAt: time))
                notes[index].changedAt = time
                sort()
                if let note = note(id) { write(note) }
            case .failure(let error):
                failures.append(CopyFailure(fileName: source.lastPathComponent, reason: error.localizedDescription))
            }
        }

        copying[id] = copying[id].flatMap { $0 > 1 ? $0 - 1 : nil }
        if !failures.isEmpty { copyFailures[id, default: []] += failures }
        return failures
    }

    /// Takes an attachment out of the note, saves the note, then deletes the copy.
    func removeAttachment(_ attachmentID: NoteAttachment.ID, from id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }),
            let position = notes[index].attachments.firstIndex(where: { $0.id == attachmentID })
        else { return }

        let attachment = notes[index].attachments.remove(at: position)
        notes[index].changedAt = wholeSeconds(now())
        sort()
        if let note = note(id) { write(note) }
        do {
            try FileManager.default.removeItem(at: url(of: attachment, in: id))
        } catch CocoaError.fileNoSuchFile {
            // Gone already.
        } catch {
            saveError = error.localizedDescription
        }
    }

    // MARK: The folder

    private func noteFolder(_ id: Note.ID) -> URL {
        folder.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func attachmentsFolder(_ id: Note.ID) -> URL {
        noteFolder(id).appending(path: "attachments", directoryHint: .isDirectory)
    }

    @discardableResult
    private func write(_ note: Note) -> Bool {
        do {
            try FileManager.default.createDirectory(at: noteFolder(note.id), withIntermediateDirectories: true)
            try note.encoded().write(to: Self.noteFile(of: note.id, in: folder), options: .atomic)
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    /// Reads the folder of each note. A missing `folder` means no notes yet.
    private func load() {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }

        for entry in entries {
            guard let id = UUID(uuidString: entry.lastPathComponent) else { continue }
            let file = Self.noteFile(of: id, in: folder)
            guard fileManager.fileExists(atPath: file.path) else { continue }
            do {
                notes.append(try Note.decode(Data(contentsOf: file)))
            } catch {
                unreadableCount += 1
            }
        }
        sort()
        // Left empty when Tug last quit.
        delete(Set(notes.filter(\.isEmpty).map(\.id)))
    }

    private func sort() {
        notes.sort { a, b in
            if a.changedAt != b.changedAt { return a.changedAt > b.changedAt }
            if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    private func wholeSeconds(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }
}
