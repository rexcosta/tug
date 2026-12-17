import Foundation
import Testing
@testable import DashboardCore

private final class Clock { var now = at("2026-12-17T10:00:00Z") }
private final class Deleted { var ids: Set<Note.ID> = [] }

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
        try await Task.sleep(for: .milliseconds(300))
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
}
