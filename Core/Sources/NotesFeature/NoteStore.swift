import Foundation
import Observation
import Shared

/// The person's notes: a folder for each, named by its ID, with its `note.json` and the copies of its
/// attachments. Typing is saved a moment after it stops; everything else at once.
@MainActor @Observable
public final class NoteStore: NoteTaking {
    private static let folder = "Notes"
    static func folder(of id: Note.ID) -> String { "\(folder)/\(id.uuidString)" }
    static func file(of id: Note.ID) -> String { "\(folder(of: id))/note.json" }
    static func attachments(of id: Note.ID) -> String { "\(folder(of: id))/attachments" }

    /// A file that could not be attached, named as the person knows it, and why.
    struct CopyFailure: Equatable, Sendable {
        var fileName: String
        var reason: String

        init(fileName: String, reason: String) {
            self.fileName = fileName
            self.reason = reason
        }
    }

    private struct Deleted: LocalizedError { let errorDescription: String? = "The note was deleted." }

    /// The note changed last first.
    private(set) var notes: [Note] = []
    private(set) var selection: Set<Note.ID> = []
    var search = ""
    /// Notes whose `note.json` could not be read. Their folders stay as they are, and Tug never writes them.
    private(set) var unreadableCount = 0
    /// The name of a note that a reminder asked for, and that is gone.
    var notFound: String?
    /// What the person types on the dashboard, until it is a note. Here, and not in the view, because the dashboard can close in the meantime.
    var quickNote = ""
    /// How many groups of files are still being copied into each note. The store keeps it, and not the
    /// view, because the person may select another note while large files copy.
    private(set) var copying: [Note.ID: Int] = [:]
    /// The files that could not be attached to each note, until the window has shown them.
    var copyFailures: [Note.ID: [CopyFailure]] = [:]

    @ObservationIgnored private let storage: any Storage
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let saveDelay: Duration
    @ObservationIgnored private let onDelete: (Set<Note.ID>) -> Void
    @ObservationIgnored private let onSave: (Note) -> Void
    @ObservationIgnored private let showWindow: () -> Void
    /// The notes with changes that wait for the timer.
    @ObservationIgnored private var unsaved: Set<Note.ID> = []
    @ObservationIgnored private var saveTimer: Task<Void, Never>?
    /// Whether the window closed. It keeps its selection for the next time.
    @ObservationIgnored public private(set) var isLeft = false
    /// The names that copies still running hold, for each note, so that two drops never pick one name.
    @ObservationIgnored private var reserved: [Note.ID: Set<String>] = [:]

    /// `onDelete` gets the IDs of deleted notes, so that the app can take back their reminders. `onSave` gets each note that was saved, because its
    /// reminders need its title. `showWindow` opens the Notes window.
    public init(
        storage: any Storage, now: @escaping () -> Date = Date.init, saveDelay: Duration = .seconds(1),
        onDelete: @escaping (Set<Note.ID>) -> Void = { _ in }, onSave: @escaping (Note) -> Void = { _ in }, showWindow: @escaping () -> Void = {}
    ) {
        self.storage = storage
        self.now = now
        self.saveDelay = saveDelay
        self.onDelete = onDelete
        self.onSave = onSave
        self.showWindow = showWindow
        load()
    }

    // MARK: What shows

    /// The notes that match the search, the note changed last first.
    var shown: [Note] { notes.filter { $0.matches(search) } }

    public func note(_ id: Note.ID) -> Note? { notes.first { $0.id == id } }

    // MARK: Changes

    /// Makes a note and selects it. One with text is saved at once, and clears the search, which could hide it.
    @discardableResult
    public func add(text: String = "") -> Note {
        if !text.isEmpty { search = "" }
        let note = insert(text)
        select([note.id])
        return note
    }

    /// Makes a note of the quick note, unless that is blank. The Notes window stays as it is, also when a new note is open there.
    public func saveQuickNote() {
        guard !quickNote.isBlank else { return }
        insert(quickNote)
        quickNote = ""
    }

    @discardableResult private func insert(_ text: String) -> Note {
        let note = Note(text: text, createdAt: wholeSeconds(now()))
        notes.append(note)
        sort()
        write(note)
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

    /// Shows a note, such as that of a reminder: clears the search, so that the note shows, and selects only it.
    /// For a note that is gone, sets `notFound` to the name the reminder knows.
    public func reveal(_ id: Note.ID, name: String) {
        guard note(id) != nil else {
            notFound = name
            return
        }
        search = ""
        select([id])
    }

    /// Shows notes whose files came back from an older version.
    public func show(broughtBack ids: Set<Note.ID>) {
        guard !ids.isEmpty else { return }
        for id in ids where note(id) == nil {
            if let note = storage.read(Self.file(of: id)).flatMap({ try? Note.decode($0) }) { notes.append(note) }
        }
        sort()
        search = ""
        select(ids.filter { note($0) != nil })
        showWindow()
    }

    /// Nil when Tug can't show the note, or nothing is in it.
    public static func title(ofSaved text: Data) -> String? {
        guard let note = try? Note.decode(text), !note.isEmpty else { return nil }
        return note.title
    }

    /// Selects these notes, and saves. The empty notes that lose the selection are deleted.
    func select(_ ids: Set<Note.ID>) {
        isLeft = false
        let left = selection.subtracting(ids)
        selection = ids
        flush()
        deleteEmpty(left)
    }

    /// For when the window closes, or Tug: saves, and deletes the selected notes that are empty.
    public func leave() {
        isLeft = true
        flush()
        deleteEmpty(selection)
    }

    /// For when the window opens again, or Tug doesn't quit after all.
    public func enter() { isLeft = false }

    /// Deletes notes with their folders, which go to the Trash. Then tells `onDelete`.
    func delete(_ ids: Set<Note.ID>) {
        guard !ids.isEmpty else { return }
        // So that the last words are in the Trash too.
        flush()
        notes.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
        for id in ids { storage.remove(Self.folder(of: id)) }
        onDelete(ids)
    }

    /// Whether something was typed since the last save. Tug doesn't quit while this is true, so a blank quick note, which never becomes a note,
    /// doesn't count.
    public var hasUnsaved: Bool { !unsaved.isEmpty || !quickNote.isBlank }

    /// Saves every change that waits.
    func flush() {
        saveTimer?.cancel()
        saveTimer = nil
        for note in notes where unsaved.contains(note.id) { write(note) }
        unsaved = []
    }

    private func deleteEmpty(_ ids: Set<Note.ID>) {
        delete(Set(notes.filter { ids.contains($0.id) && staysEmpty($0) }.map(\.id)))
    }

    /// Nothing is in it, and no file is on its way.
    private func staysEmpty(_ note: Note) -> Bool { note.isEmpty && copying[note.id] == nil }

    // MARK: Attachments

    func url(of attachment: NoteAttachment, in id: Note.ID) -> URL {
        storage.url(of: "\(Self.attachments(of: id))/\(attachment.fileName)")
    }

    /// Copies files into the note, in the order given, and saves the note after each copy. Folders are refused.
    /// Returns the files that could not be added, with the reason, and keeps them in `copyFailures` too.
    /// `copying` counts the call while it runs.
    @discardableResult
    func addAttachments(_ files: [URL], to id: Note.ID) async -> [CopyFailure] {
        copying[id, default: 0] += 1
        defer {
            copying[id] = copying[id].flatMap { $0 > 1 ? $0 - 1 : nil }
            // The person may have left the note in the meantime, and nothing came into it.
            if isLeft || !selection.contains(id) { deleteEmpty([id]) }
        }
        // One question for all of them, before the first copy.
        guard let place = await storage.place(for: files) else { return [] }

        // Every name is taken before the first copy starts. A file that a cut-short copy left in the
        // folder, which note.json doesn't list, holds its name too.
        let leftInFolder = storage.names(in: Self.attachments(of: id))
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
            defer { reserved[id]?.remove(name) }
            do {
                // The person can delete the note while its files are copied.
                guard note(id) != nil else { throw Deleted() }
                let size = try await storage.copy(source, to: "\(Self.attachments(of: id))/\(name)", as: place)
                guard let index = notes.firstIndex(where: { $0.id == id }) else {
                    // The copy must not bring its folder back.
                    storage.remove(Self.folder(of: id))
                    throw Deleted()
                }
                let time = wholeSeconds(now())
                notes[index].attachments.append(NoteAttachment(fileName: name, size: size, addedAt: time))
                notes[index].changedAt = time
                sort()
                if let note = note(id) { write(note) }
            } catch {
                failures.append(CopyFailure(fileName: source.lastPathComponent, reason: error.localizedDescription))
            }
        }

        if !failures.isEmpty { copyFailures[id, default: []] += failures }
        return failures
    }

    /// Takes an attachment out of the note, saves the note, then removes the copy. When nothing is left in the note, and no file is on its
    /// way, all of it goes to the Trash, so that it can come back as one. It stays open until the person leaves it.
    func removeAttachment(_ attachmentID: NoteAttachment.ID, from id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }),
            let position = notes[index].attachments.firstIndex(where: { $0.id == attachmentID })
        else { return }

        let attachment = notes[index].attachments.remove(at: position)
        notes[index].changedAt = wholeSeconds(now())
        let note = notes[index]
        sort()
        // Also when nothing else is in it: the next start takes an empty note away, and must not find one that lists a file that is gone.
        if note.isEmpty, !staysEmpty(note), let data = try? note.encoded() { storage.write(data, to: Self.file(of: id)) } else { write(note) }
        storage.remove(staysEmpty(note) ? Self.folder(of: id) : "\(Self.attachments(of: id))/\(attachment.fileName)")
    }

    // MARK: The files

    /// An empty note isn't saved, so none is left behind, not even in the Trash. One that had something keeps that until the person leaves it.
    private func write(_ note: Note) {
        guard !note.isEmpty, let data = try? note.encoded() else { return }
        storage.write(data, to: Self.file(of: note.id))
        onSave(note)
    }

    private func load() {
        for name in storage.names(in: Self.folder) {
            guard let id = UUID(uuidString: name), let data = storage.read(Self.file(of: id)) else { continue }
            do {
                notes.append(try Note.decode(data))
            } catch {
                unreadableCount += 1
            }
        }
        sort()
        // An older Tug saved these too.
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
