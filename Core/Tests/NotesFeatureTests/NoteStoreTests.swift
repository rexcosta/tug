import Foundation
import Shared
import Testing
import TestSupport
@testable import NotesFeature

private final class Clock { var now = at("2026-12-17T10:00:00Z") }
private final class Deleted { var ids: Set<Note.ID> = [] }
private final class Shown { var times = 0 }

@MainActor @Suite struct NoteStoreTests {
    private let folder = try! temporaryFolder()
    private let clock = Clock()
    private let deleted = Deleted()

    private func makeStore(saveDelay: Duration = .seconds(60)) -> NoteStore {
        NoteStore(folder: folder, now: { [clock] in clock.now }, saveDelay: saveDelay, onDelete: { [deleted] in deleted.ids.formUnion($0) })
    }

    private func saved(_ id: Note.ID) throws -> Note {
        try Note.decode(Data(contentsOf: NoteStore.noteFile(of: id, in: folder)))
    }

    @Test func theFirstStartHasNoNotesAndTheFirstNoteMakesTheFolder() {
        let missing = folder.appending(path: "Tug/Notes")
        let store = NoteStore(folder: missing)
        #expect(store.notes.isEmpty && store.unreadableCount == 0 && store.saveError == nil)
        let note = store.add()
        #expect(FileManager.default.fileExists(atPath: NoteStore.noteFile(of: note.id, in: missing).path))
    }

    @Test func aNewNoteIsSelectedAndWrittenAtOnce() throws {
        let store = makeStore()
        let note = store.add()
        #expect(store.selection == [note.id])
        #expect(try saved(note.id) == note)
    }

    /// As one that is made from a news item.
    @Test func aNoteWithTextIsSavedSelectedAndShown() throws {
        let store = makeStore()
        store.search = "something else"
        let note = store.add(text: "Item 7\nhttps://example.com/7")
        #expect(store.search == "" && store.shown.map(\.id) == [note.id] && store.selection == [note.id])
        #expect(try saved(note.id).text == "Item 7\nhttps://example.com/7")
    }

    @Test func textWaitsForTheDelayOrAFlush() throws {
        let store = makeStore()
        let note = store.add()
        store.setText("Release checklist", of: note.id)
        #expect(try saved(note.id).text == "")
        store.flush()
        #expect(try saved(note.id).text == "Release checklist")
        #expect(makeStore().note(note.id)?.text == "Release checklist")
    }

    @Test func theTimerSavesByItself() async throws {
        let store = makeStore(saveDelay: .milliseconds(20))
        let note = store.add()
        store.setText("Soon", of: note.id)
        await until { (try? saved(note.id).text) == "Soon" }
        #expect(try saved(note.id).text == "Soon")
    }

    @Test func datesAreWholeSeconds() {
        clock.now += 0.75
        #expect(makeStore().add().createdAt == at("2026-12-17T10:00:00Z"))
    }

    @Test func theNoteChangedLastComesFirst() {
        let store = makeStore()
        let first = store.add()
        store.setText("first", of: first.id)
        clock.now += 60
        let second = store.add()
        store.setText("second", of: second.id)
        clock.now += 60
        #expect(store.notes.map(\.text) == ["second", "first"])
        store.setText("first, changed", of: first.id)
        #expect(store.notes.map(\.text) == ["first, changed", "second"])
    }

    @Test func theSearchShowsOnlyTheNotesThatMatch() {
        let store = makeStore()
        let crash = store.add()
        store.setText("Login crash", of: crash.id)
        store.setText("Release", of: store.add().id)
        store.search = "login"
        #expect(store.shown.map(\.id) == [crash.id])
    }

    @Test func anEmptyNoteThatLosesTheSelectionIsDeleted() {
        let store = makeStore()
        let empty = store.add()
        let other = store.add()
        #expect(store.note(empty.id) == nil && store.selection == [other.id])
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: empty.id.uuidString).path))
        #expect(deleted.ids == [empty.id])
    }

    @Test func closingTheWindowDeletesTheSelectedNotesThatAreEmpty() throws {
        let store = makeStore()
        let kept = store.add()
        store.setText("keep", of: kept.id)
        let empty = store.add()
        store.select([kept.id, empty.id])
        store.leave()
        #expect(store.notes.map(\.id) == [kept.id] && store.selection == [kept.id])
        #expect(try saved(kept.id).text == "keep")
    }

    @Test func deletingNotesRemovesTheirFoldersAndTellsTheApp() throws {
        let store = makeStore()
        let a = store.add()
        store.setText("a", of: a.id)
        let b = store.add()
        store.setText("b", of: b.id)
        store.delete([a.id, b.id])
        #expect(store.notes.isEmpty && store.selection.isEmpty && deleted.ids == [a.id, b.id])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func aNoteThatCantBeReadIsLeftOutAndLeftAlone() throws {
        let store = makeStore()
        let good = store.add()
        store.setText("good", of: good.id)
        store.flush()
        let broken = folder.appending(path: "\(UUID().uuidString)/note.json")
        let newer = folder.appending(path: "\(UUID().uuidString)/note.json")
        try write("{ not json", to: broken)
        try write(#"{"format":2}"#, to: newer)
        try FileManager.default.createDirectory(at: folder.appending(path: UUID().uuidString), withIntermediateDirectories: true)

        let next = makeStore()
        #expect(next.notes.map(\.id) == [good.id] && next.unreadableCount == 2)
        #expect(try String(contentsOf: broken, encoding: .utf8) == "{ not json")
        #expect(try String(contentsOf: newer, encoding: .utf8) == #"{"format":2}"#)
    }

    @Test func anEmptyNoteFoundAtStartIsDeleted() {
        let empty = makeStore().add()
        #expect(makeStore().note(empty.id) == nil && deleted.ids == [empty.id])
    }

    @Test func revealingANoteClearsTheSearchAndSelectsIt() {
        let store = makeStore()
        let a = store.add()
        store.setText("a", of: a.id)
        store.setText("b", of: store.add().id)
        store.search = "b"
        store.reveal(a.id, name: "a")
        #expect(store.search.isEmpty && store.selection == [a.id] && store.notFound == nil)
    }

    @Test func revealingANoteThatIsGoneSaysSo() {
        let store = makeStore()
        store.reveal(UUID(), name: "Old plan")
        #expect(store.notFound == "Old plan")
    }
}

@MainActor @Suite struct NoteAttachmentTests {
    private let folder = try! temporaryFolder()
    private let sources = try! temporaryFolder()

    private func file(_ path: String, _ text: String = "data") throws -> URL {
        let url = sources.appending(path: path)
        try write(text, to: url)
        return url
    }

    @Test func aFileIsCopiedWithItsNameAndSizeAndSavedAtOnce() async throws {
        let store = NoteStore(folder: folder)
        let note = store.add()
        let source = try file("crash.png", "12345")
        #expect(await store.addAttachments([source], to: note.id).isEmpty)
        let attachment = try #require(store.note(note.id)?.attachments.first)
        #expect(attachment.fileName == "crash.png" && attachment.size == 5)
        #expect(try String(contentsOf: store.url(of: attachment, in: note.id), encoding: .utf8) == "12345")
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(NoteStore(folder: folder).note(note.id)?.attachments == [attachment])
    }

    @Test func aTakenNameGetsANumberWithCaseIgnored() async throws {
        let store = NoteStore(folder: folder)
        let note = store.add()
        await store.addAttachments([try file("a/crash.png")], to: note.id)
        await store.addAttachments([try file("b/Crash.png")], to: note.id)
        #expect(store.note(note.id)?.attachments.map(\.fileName) == ["crash.png", "Crash 2.png"])
    }

    @Test func filesDroppedTwiceAtOnceEachGetTheirOwnName() async throws {
        let store = NoteStore(folder: folder)
        let note = store.add()
        async let first = store.addAttachments([try file("a/log.txt", "a")], to: note.id)
        async let second = store.addAttachments([try file("b/log.txt", "b")], to: note.id)
        _ = try await (first, second)
        let names = Set(store.note(note.id)?.attachments.map(\.fileName) ?? [])
        #expect(names == ["log.txt", "log 2.txt"])
        let texts = try names.map { try String(contentsOf: NoteStore.attachmentFile($0, of: note.id, in: folder), encoding: .utf8) }
        #expect(Set(texts) == ["a", "b"])
    }

    @Test func aFolderIsRefusedAndTheOtherFilesAreKept() async throws {
        let store = NoteStore(folder: folder)
        let note = store.add()
        let logs = sources.appending(path: "logs")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let failures = await store.addAttachments([logs, try file("b.txt")], to: note.id)
        #expect(failures == [.init(fileName: "logs", reason: "Folders can’t be attached.")])
        #expect(store.note(note.id)?.attachments.map(\.fileName) == ["b.txt"])
    }

    @Test func aMissingFileIsReportedByItsName() async {
        let store = NoteStore(folder: folder)
        let note = store.add()
        #expect(await store.addAttachments([sources.appending(path: "gone.txt")], to: note.id).map(\.fileName) == ["gone.txt"])
    }

    @Test func removingAnAttachmentDeletesTheCopy() async throws {
        let store = NoteStore(folder: folder)
        let note = store.add()
        await store.addAttachments([try file("a.txt")], to: note.id)
        let attachment = try #require(store.note(note.id)?.attachments.first)
        let copy = store.url(of: attachment, in: note.id)
        store.removeAttachment(attachment.id, from: note.id)
        #expect(store.note(note.id)?.attachments.isEmpty == true && !FileManager.default.fileExists(atPath: copy.path))
    }

    @Test func aNoteWithOnlyAnAttachmentIsKeptWhenLeft() async throws {
        let store = NoteStore(folder: folder)
        let note = store.add()
        await store.addAttachments([try file("a.txt")], to: note.id)
        store.select([])
        #expect(store.note(note.id) != nil)
    }

    @Test func deletingANoteDeletesItsAttachments() async throws {
        let store = NoteStore(folder: folder)
        let note = store.add()
        await store.addAttachments([try file("a.txt")], to: note.id)
        store.delete([note.id])
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: note.id.uuidString).path))
    }

    /// A copy that a quit or a crash cut short leaves a file that note.json doesn't list.
    @Test func aFileLeftInTheFolderKeepsItsName() async throws {
        let store = NoteStore(folder: folder)
        let note = store.add()
        try write("partial", to: NoteStore.attachmentFile("crash.png", of: note.id, in: folder))
        #expect(await store.addAttachments([try file("crash.png", "whole")], to: note.id).isEmpty)
        #expect(store.note(note.id)?.attachments.map(\.fileName) == ["crash 2.png"])
    }

    /// The person may select another note while large files copy: the window must still say what failed.
    @Test func copyFailuresStayAfterThePersonLeavesTheNote() async throws {
        let store = NoteStore(folder: folder)
        let note = store.add()
        store.setText("keep", of: note.id)
        await store.addAttachments([sources.appending(path: "gone.txt")], to: note.id)
        store.select([])
        #expect(store.copyFailures[note.id]?.map(\.fileName) == ["gone.txt"])
    }

    /// As from a capture in the Emulators window.
    @Test func aNoteForAnotherWindowHasItsFilesAndShows() async throws {
        let shown = Shown()
        let store = NoteStore(folder: folder, showWindow: { shown.times += 1 })
        let notes: any NoteTaking = store
        notes.makeNote(text: "iPhone 17 (iOS 27.2)", files: [try file("login.png", "12345")])
        let note = try #require(store.notes.first)
        #expect(store.selection == [note.id] && shown.times == 1)
        await until { store.note(note.id)?.attachments.isEmpty == false }
        let saved = NoteStore(folder: folder).note(note.id)
        #expect(saved?.text == "iPhone 17 (iOS 27.2)" && saved?.attachments.map(\.fileName) == ["login.png"])
    }

    /// The person can delete a capture in Finder before they click. The Notes window says so.
    @Test func aNoteForAnotherWindowSaysWhichFileIsMissing() async throws {
        let store = NoteStore(folder: folder)
        store.makeNote(text: "iPhone 17 (iOS 27.2)", files: [sources.appending(path: "gone.png")])
        let note = try #require(store.notes.first)
        await until { store.copyFailures[note.id] != nil }
        #expect(store.copyFailures[note.id]?.map(\.fileName) == ["gone.png"] && store.note(note.id)?.text == "iPhone 17 (iOS 27.2)")
    }

    @Test func theCountOfRunningCopiesEndsAtNothing() async throws {
        let store = NoteStore(folder: folder)
        let note = store.add()
        await store.addAttachments([try file("a.txt")], to: note.id)
        #expect(store.copying[note.id] == nil && store.copyFailures.isEmpty)
    }
}
