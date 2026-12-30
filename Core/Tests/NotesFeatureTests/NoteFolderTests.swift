import Foundation
import Shared
import StorageFeature
import Testing
import TestSupport
@testable import NotesFeature

/// On a disk, where things take a while and can fail. `MemoryStorage` does everything at once.
@MainActor @Suite struct NoteFolderTests {
    private let place = try! Place()

    private func text(of id: Note.ID, in folder: URL) throws -> String {
        try Note.decode(Data(contentsOf: folder.appending(path: "\(id.uuidString)/note.json"))).text
    }

    @Test func aNoteComesBackAtTheNextStart() async throws {
        let picture = try temporaryFolder().appending(path: "x.png")
        try write("picture", to: picture)
        let id: Note.ID
        do {
            let storage = try await place.open(), store = NoteStore(storage: storage)
            id = store.add(text: "Release").id
            #expect(await store.addAttachments([picture], to: id).isEmpty)
            store.setText("Release checklist", of: id)
            store.leave()
            #expect(await storage.finish() == nil)
        }
        let store = NoteStore(storage: try await place.open())
        let note = try #require(store.note(id)), attachment = try #require(note.attachments.first)
        #expect(try note.text == "Release checklist" && String(contentsOf: store.url(of: attachment, in: id), encoding: .utf8) == "picture")
    }

    /// Also when nothing of it was saved yet.
    @Test(arguments: ["", "Release"]) func aDeletedNoteIsInTheTrashWithItsLastWords(before: String) async throws {
        let storage = try await place.open(), store = NoteStore(storage: storage, saveDelay: .seconds(60))
        let note = store.add(text: before)
        store.setText("Release checklist", of: note.id)
        store.delete([note.id])
        #expect(await storage.finish() == nil)
        #expect(try text(of: note.id, in: place.bin) == "Release checklist" && contents(of: place.file("Data/Notes")).isEmpty)
    }

    /// Otherwise its file would list an attachment that is gone, until the person leaves the note.
    @Test func aNoteThatLosesAllItHasGoesToTheTrashAsOne() async throws {
        let picture = try temporaryFolder().appending(path: "x.png")
        try write("picture", to: picture)
        let storage = try await place.open(), store = NoteStore(storage: storage), id = store.add().id
        await store.addAttachments([picture], to: id)
        store.removeAttachment(try #require(store.note(id)?.attachments.first).id, from: id)
        #expect(await storage.finish() == nil)
        #expect(contents(of: place.file("Data/Notes")).isEmpty && contents(of: place.bin) == [id.uuidString])
        #expect(contents(of: place.bin.appending(path: id.uuidString)) == ["attachments", "note.json"])
        // It is still open, like a new one.
        #expect(store.selection == [id])
        store.setText("Later", of: id)
        store.leave()
        #expect(await storage.finish() == nil)
        #expect(try text(of: id, in: place.file("Data/Notes")) == "Later")
    }
}
