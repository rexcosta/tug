import Foundation
import Shared
import SwiftUI
import Testing
import TestSupport
import VersionedFolder
@testable import StorageFeature

/// With the real git.
@MainActor @Suite(.oneAtATime) struct DeletedNotesTests {
    private let place = try! Place(keepsHistory: true)
    private let gone = UUID(), stays = UUID()
    private func file(_ id: UUID, _ name: String = "note.json") -> String { "Notes/\(id.uuidString)/\(name)" }

    /// One note is deleted, with a small and a large attachment, and one is still there.
    private func storageWithADeletedNote() async throws -> FolderStorage {
        let storage = try await place.open(), files = try temporaryFolder()
        let small = files.appending(path: "list.json"), large = files.appending(path: "a.mov")
        try write("[1]", to: small)
        try makeFile(large, bytes: 10_000_001)
        _ = try await storage.copy(small, to: file(gone, "attachments/list.json"))
        _ = try await storage.copy(large, to: file(gone, "attachments/a.mov"))
        storage.write(Data("gone".utf8), to: file(gone))
        storage.write(Data("stays".utf8), to: file(stays))
        storage.write(Data("1".utf8), to: "reminders.json")
        _ = try await storage.versions()
        storage.remove("Notes/\(gone.uuidString)")
        _ = try await storage.versions()
        return storage
    }

    /// The row says "1 note deleted", and the note is in the version before it.
    @Test(arguments: [0, 1]) func aDeletedNoteIsOffered(row: Int) async throws {
        let storage = try await storageWithADeletedNote(), version = try await storage.versions()[row]
        let found = try await storage.deletedNotes(in: version.id)
        #expect(found.notes.map(\.id) == [gone] && found.notes.first?.text == Data("gone".utf8))
        #expect(found.notes.first?.files.keys.sorted() == [file(gone, "attachments/a.mov"), file(gone, "attachments/list.json")])
    }

    /// Tug also looks into the version before, and the files of the first one have to outlast that.
    @Test func anAttachmentThatTheVersionBeforeDoesNotHaveComesBack() async throws {
        let storage = try await place.open(), list = try temporaryFolder().appending(path: "list.json")
        try write("[1]", to: list)
        storage.write(Data("new".utf8), to: file(gone))
        _ = try await storage.versions()
        _ = try await storage.copy(list, to: file(gone, "attachments/list.json"))
        storage.write(Data("gone".utf8), to: file(gone))
        let version = try #require(try await storage.versions().first).id
        storage.remove("Notes/\(gone.uuidString)")
        let found = try await storage.deletedNotes(in: version)
        #expect(try await storage.bringBack(found.notes).isEmpty)
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/" + file(gone)) == "gone" && place.text("Data/" + file(gone, "attachments/list.json")) == "[1]")
    }

    @Test func onlyTheNoteComesBack() async throws {
        let storage = try await storageWithADeletedNote()
        storage.write(Data("2".utf8), to: "reminders.json")
        let found = try await storage.deletedNotes(in: try await storage.versions()[1].id)
        let missing = try await storage.bringBack(found.notes)
        #expect(await storage.finish() == nil && missing.isEmpty)
        #expect(place.text("Data/reminders.json") == "2" && place.text("Data/" + file(gone)) == "gone")
        #expect(try String(contentsOf: storage.url(of: file(gone, "attachments/list.json")), encoding: .utf8) == "[1]")
        let large = storage.url(of: file(gone, "attachments/a.mov"))
        #expect(try large.resourceValues(forKeys: [.fileSizeKey]).fileSize == 10_000_001)
        #expect(try await storage.versions().first?.title == "Notes")
    }

    @Test func lookingChangesNothing() async throws {
        let storage = try await storageWithADeletedNote(), versions = try await storage.versions()
        let files = {
            let paths = try FileManager.default.subpathsOfDirectory(atPath: place.url.path).filter { !$0.hasPrefix("History") }
            return Dictionary(uniqueKeysWithValues: paths.map { ($0, try? Data(contentsOf: place.file($0))) })
        }
        let before = try files()
        let folder: URL
        do {
            let found = try await storage.deletedNotes(in: versions[0].id)
            folder = found.folder
            #expect(FileManager.default.fileExists(atPath: folder.path))
        }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(try files() == before && contents(of: place.bin).isEmpty)
        #expect(try await storage.versions() == versions)
    }

    /// Someone deleted it in Finder, or the folder was put back without its large files.
    @Test func theTextComesBackWithoutAnAttachmentThatIsGone() async throws {
        let storage = try await storageWithADeletedNote()
        for name in contents(of: place.file("Large Files")) { try FileManager.default.removeItem(at: place.file("Large Files/\(name)")) }
        let found = try await storage.deletedNotes(in: try await storage.versions()[0].id)
        #expect(try await storage.bringBack(found.notes) == ["a.mov"])
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/" + file(gone)) == "gone" && place.text("Data/" + file(gone, "attachments/list.json")) == "[1]")
    }

    /// As after Tug was stopped while it looked: such a copy has everything that was ever deleted.
    @Test func aCopyThatWasLeftBehindGoesWithTheOlderVersions() async throws {
        let storage = try await storageWithADeletedNote()
        let left = FileManager.default.temporaryDirectory.appending(path: DeletedNotes.folderName(for: storage.places) + "left")
        try write("password", to: left.appending(path: "History.git/HEAD"))
        try await storage.deleteOlderVersions()
        #expect(!FileManager.default.fileExists(atPath: left.path))
    }

    @Test func aNoteThatCanNotComeBackLeavesNothing() async throws {
        let storage = try await storageWithADeletedNote()
        let found = try await storage.deletedNotes(in: try await storage.versions()[0].id)
        try setRights(0, of: try #require(found.notes[0].files[file(gone, "attachments/list.json")]))
        await #expect(throws: StorageError.self) { _ = try await storage.bringBack(found.notes) }
        #expect(await storage.finish() == nil)
        #expect(contents(of: place.file("Data/Notes")) == [stays.uuidString])
        #expect(storage.names(in: "Notes") == [stays.uuidString])
    }

    @Test func withoutAHistoryThereIsAReason() async throws {
        try write("in the way", to: place.history)
        let storage = try await place.open()
        await #expect(throws: StorageError.self) { _ = try await storage.deletedNotes(in: "abc") }
    }

    @Test func theSheetBringsBackWhatIsChosen() async throws {
        let storage = try await storageWithADeletedNote()
        let deleted = try await storage.deletedNotes(in: try await storage.versions()[0].id)
        var back: Set<UUID> = []
        let one = FoundNotes(deleted: deleted, titles: [(gone, "Gone")])
        #expect(press("Bring Back", in: draw(FoundNotesView(found: one) { back = $0 })))
        #expect(back == [gone])
        let none = draw(FoundNotesView(found: FoundNotes(deleted: deleted, titles: [])) { _ in })
        #expect(!press("Bring Back", in: none) && press("OK", in: none))
    }

    @Test func theProblemOfAStepHasABarUntilThePersonHasSeenIt() async throws {
        let folder = place.folder(), storage = try #require(await folder.open())
        let pressesOK = { press("OK", in: draw(Text("content").folderProblems(of: storage, in: folder))) }
        #expect(!pressesOK())
        folder.stepProblem = "It isn’t there."
        #expect(pressesOK() && folder.stepProblem == nil && !pressesOK())
    }
}
