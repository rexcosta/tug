import Foundation
import Shared
import Testing
import TestSupport
@testable import NotesFeature

private final class Clock { var now = at("2026-12-17T10:00:00Z") }
private final class Deleted { var ids: Set<Note.ID> = [] }
private final class Shown { var times = 0 }
private final class Saved { var notes: [Note] = [] }

@MainActor @Suite struct NoteStoreTests {
    private let storage = MemoryStorage()
    private let clock = Clock()
    private let deleted = Deleted()

    private func makeStore(saveDelay: Duration = .seconds(60)) -> NoteStore {
        NoteStore(storage: storage, now: { [clock] in clock.now }, saveDelay: saveDelay, onDelete: { [deleted] in deleted.ids.formUnion($0) })
    }

    private func saved(_ id: Note.ID) throws -> Note? {
        try storage.read("Notes/\(id.uuidString)/note.json").map(Note.decode)
    }

    @Test func theFirstStartHasNoNotes() {
        let store = makeStore()
        #expect(store.notes.isEmpty && store.unreadableCount == 0 && storage.files.isEmpty)
    }

    /// Otherwise each one that the person makes and leaves would end up in the Trash.
    @Test func anEmptyNoteIsSelectedAndHasNoFile() {
        let store = makeStore()
        let note = store.add()
        store.setText("  \n", of: note.id)
        store.flush()
        #expect(store.selection == [note.id] && storage.files.isEmpty)
    }

    /// It is in the Trash then, with what was in it.
    @Test func aNoteWithoutTextKeepsItsLastTextUntilItIsLeft() throws {
        let store = makeStore()
        let note = store.add(text: "Release checklist")
        store.setText("", of: note.id)
        store.flush()
        #expect(try saved(note.id)?.text == "Release checklist")
        store.leave()
        #expect(storage.files.isEmpty && store.notes.isEmpty && deleted.ids == [note.id])
    }

    /// As one that is made from a news item.
    @Test func aNoteWithTextIsSavedSelectedAndShown() throws {
        let store = makeStore()
        store.search = "something else"
        let note = store.add(text: "Item 7\nhttps://example.com/7")
        #expect(store.search == "" && store.shown.map(\.id) == [note.id] && store.selection == [note.id])
        #expect(try saved(note.id)?.text == "Item 7\nhttps://example.com/7")
    }

    /// For its reminders. With neither text nor files, a note keeps its last title there, as it keeps its last text on the disk.
    @Test func theAppHearsOfEachNoteThatIsSaved() {
        let saved = Saved(), store = NoteStore(storage: storage, saveDelay: .seconds(60), onSave: { saved.notes.append($0) })
        let note = store.add(text: "Release 1.9\n- [ ] Tag the build"), other = store.add(text: "Shopping")
        store.setText("Release 2.0\n- [ ] Tag the build", of: note.id)
        #expect(saved.notes.map(\.title) == ["Release 1.9", "Shopping"])
        store.flush()
        store.setText("", of: note.id)
        store.flush()
        #expect(saved.notes.map(\.title) == ["Release 1.9", "Shopping", "Release 2.0"] && saved.notes.map(\.id) == [note.id, other.id, note.id])
    }

    /// In the list, it has the same name.
    @Test func aNoteWithOnlyAFileIsSavedAsNewNote() throws {
        let saved = Saved(), picture = NoteAttachment(fileName: "crash.png", size: 3, addedAt: clock.now)
        let note = Note(text: "Crash at the start", createdAt: clock.now, attachments: [picture])
        storage.write(try note.encoded(), to: "Notes/\(note.id.uuidString)/note.json")
        let store = NoteStore(storage: storage, saveDelay: .seconds(60), onSave: { saved.notes.append($0) })
        store.setText("", of: note.id)
        store.flush()
        #expect(saved.notes.map(\.title) == ["New Note"] && saved.notes.map(\.id) == [note.id])
    }

    // MARK: The question about large files

    private func source(_ name: String) throws -> URL {
        let file = try temporaryFolder().appending(path: name)
        try write("x", to: file)
        return file
    }

    @Test func oneAnswerCountsForAllFiles() async throws {
        let store = makeStore(), note = store.add(text: "Note")
        var asked: [[String]] = []
        storage.placeForFiles = { asked.append($0.map(\.lastPathComponent)); return .versions }
        #expect(await store.addAttachments([try source("a.mov"), try source("b.mov")], to: note.id).isEmpty)
        #expect(asked == [["a.mov", "b.mov"]] && storage.copiedAs.count == 2 && storage.copiedAs.values.allSatisfy { $0 == .versions })
    }

    @Test func cancelAddsNothing() async throws {
        let store = makeStore(), note = store.add()
        storage.placeForFiles = { _ in nil }
        #expect(await store.addAttachments([try source("a.mov")], to: note.id).isEmpty)
        #expect(store.note(note.id)?.attachments.isEmpty == true && store.copying.isEmpty && store.copyFailures.isEmpty && storage.copiedAs.isEmpty)
        // The person went to another note while Tug asked.
        storage.placeForFiles = { _ in
            store.add(text: "Other")
            return nil
        }
        await store.addAttachments([try source("a.mov")], to: note.id)
        #expect(store.note(note.id) == nil && storage.files.count == 1)
    }

    /// Tug quits while it asks.
    @Test func anAnswerThatNeverComesLeavesNoNote() async throws {
        let store = makeStore(), note = store.add(), gate = Gate()
        storage.placeForFiles = { _ in
            await gate.pass()
            return nil
        }
        let file = try source("a.mov")
        let adding = Task { await store.addAttachments([file], to: note.id) }
        await gate.waitForArrival()
        #expect(store.copying[note.id] == 1)
        store.leave()
        #expect(storage.files.isEmpty && !store.hasUnsaved)
        await gate.open()
        _ = await adding.value
        #expect(store.notes.isEmpty)
    }

    /// From an older version of the data.
    @Test func aNoteThatIsBackShowsAtOnce() throws {
        let shown = Shown()
        let store = NoteStore(storage: storage, now: { [clock] in clock.now }, saveDelay: .seconds(60), showWindow: { shown.times += 1 })
        let there = store.add(text: "There")
        store.search = "There"
        let back = Note(text: "Back", createdAt: clock.now)
        storage.write(try back.encoded(), to: "Notes/\(back.id.uuidString)/note.json")
        store.show(broughtBack: [back.id, there.id])
        #expect(Set(store.notes.map(\.id)) == [there.id, back.id] && store.selection == [back.id, there.id])
        #expect(store.search == "" && shown.times == 1)
        store.show(broughtBack: [])
        #expect(store.selection == [back.id, there.id] && shown.times == 1)
        store.setText("Back again", of: back.id)
        store.flush()
        #expect(try saved(back.id)?.text == "Back again")
    }

    @Test func aSavedNoteHasATitleUnlessItCanNotComeBack() throws {
        let time = clock.now
        #expect(NoteStore.title(ofSaved: try Note(text: "\n Release \nmore", createdAt: time).encoded()) == "Release")
        #expect(NoteStore.title(ofSaved: try Note(text: " ", createdAt: time).encoded()) == nil)
        #expect(NoteStore.title(ofSaved: Data("{".utf8)) == nil)
    }

    @Test func textWaitsForTheDelayOrAFlush() throws {
        let store = makeStore()
        let note = store.add()
        store.setText("Release checklist", of: note.id)
        #expect(try saved(note.id) == nil)
        store.flush()
        #expect(try saved(note.id)?.text == "Release checklist")
        #expect(makeStore().note(note.id)?.text == "Release checklist")
    }

    @Test func theTimerSavesByItself() async throws {
        let store = makeStore(saveDelay: .milliseconds(20))
        let note = store.add()
        store.setText("Soon", of: note.id)
        #expect(store.hasUnsaved)
        await until { (try? saved(note.id))?.text == "Soon" }
        #expect(try saved(note.id)?.text == "Soon" && !store.hasUnsaved)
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
        #expect(try saved(kept.id)?.text == "keep")
    }

    @Test func deletingNotesRemovesTheirFoldersAndTellsTheApp() {
        let store = makeStore()
        let a = store.add()
        store.setText("a", of: a.id)
        let b = store.add()
        store.setText("b", of: b.id)
        store.delete([a.id, b.id])
        #expect(store.notes.isEmpty && store.selection.isEmpty && deleted.ids == [a.id, b.id])
        #expect(storage.names(in: "Notes").isEmpty)
    }

    @Test func aNoteThatCantBeReadIsLeftOutAndLeftAlone() throws {
        let store = makeStore()
        let good = store.add()
        store.setText("good", of: good.id)
        store.flush()
        let broken = "Notes/\(UUID().uuidString)/note.json", newer = "Notes/\(UUID().uuidString)/note.json"
        storage.write(Data("{ not json".utf8), to: broken)
        storage.write(Data(#"{"format":2}"#.utf8), to: newer)
        // An attachment whose note was never saved, and what someone else put here.
        storage.write(Data(), to: "Notes/\(UUID().uuidString)/attachments/x.png")
        storage.write(Data(), to: "Notes/other.txt")
        let files = storage.files

        let next = makeStore()
        #expect(next.notes.map(\.id) == [good.id] && next.unreadableCount == 2 && storage.files == files)
    }

    /// An older Tug saved those too.
    @Test func anEmptyNoteFoundAtStartIsDeleted() throws {
        let empty = Note(createdAt: clock.now)
        storage.write(try empty.encoded(), to: "Notes/\(empty.id.uuidString)/note.json")
        #expect(makeStore().notes.isEmpty && storage.files.isEmpty && deleted.ids == [empty.id])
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

    // MARK: The quick note on the dashboard

    @Test func aQuickNoteIsSavedAtOnceAndMakesRoomForTheNext() throws {
        let store = makeStore()
        store.quickNote = "Call the bank\nabout the card"
        store.saveQuickNote()
        let note = try #require(store.notes.first)
        #expect(try saved(note.id)?.text == "Call the bank\nabout the card" && note.createdAt == clock.now)
        #expect(store.notes.count == 1 && store.quickNote.isEmpty)
    }

    /// The window can be open next to the dashboard, with a search and a new note. Or it is closed.
    @Test func aQuickNoteLeavesTheNotesWindowAsItIs() {
        let shown = Shown()
        let store = NoteStore(storage: storage, onDelete: { [deleted] in deleted.ids.formUnion($0) }, showWindow: { shown.times += 1 })
        let new = store.add()
        store.search = "release"
        store.quickNote = "Call the bank"
        store.saveQuickNote()
        #expect(store.notes.count == 2 && store.selection == [new.id] && store.search == "release" && shown.times == 0 && deleted.ids.isEmpty)
        store.leave()
        store.quickNote = "Buy milk"
        store.saveQuickNote()
        #expect(store.notes.count == 2 && store.isLeft)
    }

    /// The person can be in the middle of a sentence when they close the Notes window.
    @Test func closingTheNotesWindowLeavesTheQuickNoteInItsField() {
        let store = makeStore()
        store.quickNote = "Call the"
        store.leave()
        #expect(store.quickNote == "Call the" && store.notes.isEmpty)
    }

    /// The Notes window can show the note that was just made, while the person types the next.
    @Test func deletingANoteLeavesTheNextOneInItsField() throws {
        let store = makeStore()
        store.quickNote = "Call the bank"
        store.saveQuickNote()
        store.quickNote = "Buy"
        store.delete([try #require(store.notes.first).id])
        #expect(store.notes.isEmpty && store.quickNote == "Buy")
    }

    /// `Features.save()` does this until nothing is unsaved, because the person can type while it waits for the disk.
    @Test func quittingMakesANoteOfTheQuickNote() {
        let store = makeStore()
        store.quickNote = "Call the"
        #expect(store.hasUnsaved)
        store.saveQuickNote()
        store.leave()
        #expect(!store.hasUnsaved && makeStore().notes.map(\.text) == ["Call the"])
    }

    /// If they counted as unsaved, quitting would never end.
    @Test(arguments: ["", " \n\t"]) func spacesAreNoQuickNote(text: String) {
        let store = makeStore()
        store.quickNote = text
        store.saveQuickNote()
        #expect(store.notes.isEmpty && store.quickNote == text && !store.hasUnsaved)
    }
}

@MainActor @Suite struct NoteAttachmentTests {
    private let storage = MemoryStorage()
    private let sources = try! temporaryFolder()

    private func file(_ path: String, _ text: String = "data") throws -> URL {
        let url = sources.appending(path: path)
        try write(text, to: url)
        return url
    }

    @Test func aFileIsCopiedWithItsNameAndSizeAndSavedAtOnce() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add()
        let source = try file("crash.png", "12345")
        #expect(await store.addAttachments([source], to: note.id).isEmpty)
        let attachment = try #require(store.note(note.id)?.attachments.first)
        #expect(attachment.fileName == "crash.png" && attachment.size == 5)
        #expect(try String(contentsOf: store.url(of: attachment, in: note.id), encoding: .utf8) == "12345")
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(NoteStore(storage: storage).note(note.id)?.attachments == [attachment])
    }

    @Test func aTakenNameGetsANumberWithCaseIgnored() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add()
        await store.addAttachments([try file("a/crash.png")], to: note.id)
        await store.addAttachments([try file("b/Crash.png")], to: note.id)
        #expect(store.note(note.id)?.attachments.map(\.fileName) == ["crash.png", "Crash 2.png"])
    }

    @Test func filesDroppedTwiceAtOnceEachGetTheirOwnName() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add()
        async let first = store.addAttachments([try file("a/log.txt", "a")], to: note.id)
        async let second = store.addAttachments([try file("b/log.txt", "b")], to: note.id)
        _ = try await (first, second)
        let names = Set(store.note(note.id)?.attachments.map(\.fileName) ?? [])
        #expect(names == ["log.txt", "log 2.txt"])
        let texts = try names.map { try String(contentsOf: storage.url(of: "Notes/\(note.id.uuidString)/attachments/\($0)"), encoding: .utf8) }
        #expect(Set(texts) == ["a", "b"])
    }

    @Test func aFolderIsRefusedAndTheOtherFilesAreKept() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add()
        let logs = sources.appending(path: "logs")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let failures = await store.addAttachments([logs, try file("b.txt")], to: note.id)
        #expect(failures == [.init(fileName: "logs", reason: "Folders can’t be attached.")])
        #expect(store.note(note.id)?.attachments.map(\.fileName) == ["b.txt"])
    }

    @Test func aMissingFileIsReportedByItsName() async {
        let store = NoteStore(storage: storage)
        let note = store.add()
        #expect(await store.addAttachments([sources.appending(path: "gone.txt")], to: note.id).map(\.fileName) == ["gone.txt"])
    }

    @Test func removingAnAttachmentRemovesOnlyItsCopy() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add()
        await store.addAttachments([try file("a.txt"), try file("b.txt")], to: note.id)
        store.removeAttachment(try #require(store.note(note.id)?.attachments.first).id, from: note.id)
        #expect(store.note(note.id)?.attachments.map(\.fileName) == ["b.txt"])
        #expect(storage.names(in: NoteStore.folder(of: note.id)) == ["attachments", "note.json"])
        #expect(storage.names(in: NoteStore.attachments(of: note.id)) == ["b.txt"])
    }

    /// The other one may be in the folder already.
    @Test func removingTheLastAttachmentKeepsTheFileThatIsBeingCopied() async throws {
        let store = NoteStore(storage: storage), note = store.add()
        await store.addAttachments([try file("a.txt")], to: note.id)
        let last = try #require(store.note(note.id)?.attachments.first)
        storage.onceCopied = { store.removeAttachment(last.id, from: note.id) }
        await store.addAttachments([try file("b.txt")], to: note.id)
        #expect(NoteStore(storage: storage).note(note.id)?.attachments.map(\.fileName) == ["b.txt"])
        #expect(storage.names(in: NoteStore.attachments(of: note.id)) == ["b.txt"])
    }

    /// From another disk, a copy can take minutes.
    @Test(arguments: [true, false]) func aNewNoteStaysWhileItsFirstFileIsCopied(closesWindow: Bool) async throws {
        let store = NoteStore(storage: storage), note = store.add()
        storage.whileCopying = { closesWindow ? store.leave() : store.select([]) }
        #expect(await store.addAttachments([try file("a.mov")], to: note.id).isEmpty)
        #expect(NoteStore(storage: storage).note(note.id)?.attachments.map(\.fileName) == ["a.mov"])
    }

    /// Nobody would leave it again. The window still says what failed.
    @Test(arguments: [true, false]) func aNewNoteWhoseCopyFailsGoesWhenItWasLeft(isLeft: Bool) async {
        let store = NoteStore(storage: storage), note = store.add()
        storage.whileCopying = { if isLeft { store.select([]) } }
        await store.addAttachments([sources.appending(path: "gone.mov")], to: note.id)
        #expect(store.notes.isEmpty == isLeft && store.copyFailures[note.id]?.map(\.fileName) == ["gone.mov"])
    }

    /// The file that is on its way isn't there yet when Tug ends.
    @Test func aNoteThatWaitsForAFileDoesNotListARemovedOneAfterAStart() async throws {
        let store = NoteStore(storage: storage), note = store.add()
        await store.addAttachments([try file("a.txt")], to: note.id)
        let last = try #require(store.note(note.id)?.attachments.first)
        var isGone = false
        storage.whileCopying = { [storage] in
            store.removeAttachment(last.id, from: note.id)
            isGone = storage.read(NoteStore.file(of: note.id)).flatMap { try? Note.decode($0) }?.isEmpty == true
        }
        await store.addAttachments([try file("b.txt")], to: note.id)
        #expect(isGone && store.note(note.id)?.attachments.map(\.fileName) == ["b.txt"])
    }

    /// The window keeps its selection when it closes, so that it shows the same note when it opens again.
    @Test(arguments: [true, false]) func aCopyThatFailsAfterTheWindowClosedTakesTheEmptyNoteAlong(isOpenAgain: Bool) async {
        let store = NoteStore(storage: storage), note = store.add()
        storage.whileCopying = {
            store.leave()
            if isOpenAgain { store.enter() }
        }
        await store.addAttachments([sources.appending(path: "gone.mov")], to: note.id)
        #expect(store.notes.isEmpty == !isOpenAgain && store.copyFailures[note.id]?.count == 1)
    }

    @Test func aNoteWithOnlyAnAttachmentIsKeptWhenLeft() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add()
        await store.addAttachments([try file("a.txt")], to: note.id)
        store.select([])
        #expect(store.note(note.id) != nil)
    }

    @Test func deletingANoteRemovesItsAttachments() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add()
        await store.addAttachments([try file("a.txt")], to: note.id)
        store.delete([note.id])
        #expect(storage.names(in: "Notes").isEmpty)
    }

    /// The copy must not bring the folder of the note back.
    @Test func aCopyIntoADeletedNoteGoesToo() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add(text: "x")
        let source = try file("a.txt")
        storage.whileCopying = { store.delete([note.id]) }
        #expect(await store.addAttachments([source], to: note.id) == [.init(fileName: "a.txt", reason: "The note was deleted.")])
        #expect(storage.names(in: "Notes").isEmpty)
    }

    /// Each copy would make another folder in the Trash.
    @Test func whatWaitsToGoIntoADeletedNoteIsNotCopied() async throws {
        let store = NoteStore(storage: storage), note = store.add(text: "x")
        let files = try ["a.txt", "b.txt", "c.txt"].map { try file($0) }
        var copies = 0
        storage.whileCopying = {
            copies += 1
            store.delete([note.id])
        }
        #expect(await store.addAttachments(files, to: note.id).map(\.reason) == Array(repeating: "The note was deleted.", count: 3))
        #expect(copies == 1)
    }

    /// A copy that a quit or a crash cut short leaves a file that note.json doesn't list.
    @Test func aFileLeftInTheFolderKeepsItsName() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add()
        storage.write(Data("partial".utf8), to: "Notes/\(note.id.uuidString)/attachments/crash.png")
        #expect(await store.addAttachments([try file("crash.png", "whole")], to: note.id).isEmpty)
        #expect(store.note(note.id)?.attachments.map(\.fileName) == ["crash 2.png"])
    }

    /// The person may select another note while large files copy: the window must still say what failed.
    @Test func copyFailuresStayAfterThePersonLeavesTheNote() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add()
        store.setText("keep", of: note.id)
        await store.addAttachments([sources.appending(path: "gone.txt")], to: note.id)
        store.select([])
        #expect(store.copyFailures[note.id]?.map(\.fileName) == ["gone.txt"])
    }

    /// As from a capture in the Emulators window.
    @Test func aNoteForAnotherWindowHasItsFilesAndShows() async throws {
        let shown = Shown()
        let store = NoteStore(storage: storage, showWindow: { shown.times += 1 })
        let notes: any NoteTaking = store
        notes.makeNote(text: "iPhone 17 (iOS 27.2)", files: [try file("login.png", "12345")])
        let note = try #require(store.notes.first)
        #expect(store.selection == [note.id] && shown.times == 1)
        await until { store.note(note.id)?.attachments.isEmpty == false }
        let saved = NoteStore(storage: storage).note(note.id)
        #expect(saved?.text == "iPhone 17 (iOS 27.2)" && saved?.attachments.map(\.fileName) == ["login.png"])
    }

    /// The person can delete a capture in Finder before they click. The Notes window says so.
    @Test func aNoteForAnotherWindowSaysWhichFileIsMissing() async throws {
        let store = NoteStore(storage: storage)
        store.makeNote(text: "iPhone 17 (iOS 27.2)", files: [sources.appending(path: "gone.png")])
        let note = try #require(store.notes.first)
        await until { store.copyFailures[note.id] != nil }
        #expect(store.copyFailures[note.id]?.map(\.fileName) == ["gone.png"] && store.note(note.id)?.text == "iPhone 17 (iOS 27.2)")
    }

    @Test func theCountOfRunningCopiesEndsAtNothing() async throws {
        let store = NoteStore(storage: storage)
        let note = store.add()
        await store.addAttachments([try file("a.txt")], to: note.id)
        #expect(store.copying[note.id] == nil && store.copyFailures.isEmpty)
    }
}
