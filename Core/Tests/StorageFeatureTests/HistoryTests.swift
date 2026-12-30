import Foundation
import Shared
import Testing
import TestSupport
@testable import StorageFeature

/// With the real git.
@MainActor @Suite struct HistoryTests {
    private let place = try! Place(keepsHistory: true)
    private let note = "Notes/6F9619FF-8B86-D011-B42D-00C04FC964FF"

    @Test func theHistoryHasTheIDOfTheFolder() async throws {
        let storage = try await place.open()
        storage.write(Data("{}".utf8), to: "actions.json")
        #expect(await storage.finish() == nil)
        await storage.makeLastVersion()
        #expect(contents(of: place.history) == ["\(try #require(place.id)).git"])
        #expect(try place.git("log", "--format=%an: %s") == "Tug: The first version\n")
        #expect(try place.git("ls-tree", "-r", "--name-only", "HEAD") == "actions.json\ntug.json\n")
    }

    @Test func oldDataIsInTheFirstVersion() async throws {
        try write(#"{"text":"old"}"#, to: place.file("\(note)/note.json"))
        place.preferences.set(["cli": ["cli/cli"]], forKey: "pins")
        try await place.open().makeLastVersion()
        #expect(try place.git("show", "HEAD:\(note)/note.json") == #"{"text":"old"}"#)
        #expect(try place.git("ls-tree", "-r", "--name-only", "HEAD").contains("github.json"))
    }

    @Test func aNoteThatIsDeletedIsInTheOlderVersionsAndNotInTheTrash() async throws {
        let storage = try await place.open()
        storage.write(Data("text".utf8), to: "\(note)/note.json")
        _ = await storage.finish()
        await storage.makeLastVersion()
        storage.remove(note)
        _ = await storage.finish()
        await storage.makeLastVersion()
        #expect(contents(of: place.bin).isEmpty && place.text("Data/\(note)/note.json") == nil)
        #expect(try place.git("show", "HEAD~1:\(note)/note.json") == "text")
        #expect(try place.git("log", "-1", "--format=%s") == "1 note deleted\n")
    }

    @Test func withoutAHistoryEverythingIsSaved() async throws {
        try write("in the way", to: place.history)
        let storage = try await place.open()
        storage.write(Data("text".utf8), to: "\(note)/note.json")
        #expect(await storage.finish() == nil && place.text("Data/\(note)/note.json") == "text")
        await storage.makeLastVersion()
        storage.remove(note)
        #expect(await storage.finish() == nil && storage.problem == nil)
        #expect(contents(of: place.bin).count == 1 && place.text("Data/\(note)/note.json") == nil)
    }

    @Test func quittingWaitsForGitOnlySoLong() async throws {
        let storage = try await place.open()
        // git needs much longer than a millisecond to read this one.
        try makeFile(place.file("Data/large.bin"), bytes: 90_000_000)
        await storage.makeLastVersion(within: .milliseconds(1))
        #expect(place.isWithoutVersions)
        await storage.makeLastVersion(within: patience)
        #expect(!place.isWithoutVersions)
    }

    /// A change waits for git, and Tug must not quit before it is on the disk.
    @Test func whatIsTypedDuringTheLastVersionIsStillToSave() async throws {
        let storage = try await place.open()
        try makeFile(place.file("Data/large.bin"), bytes: 90_000_000)
        await storage.makeLastVersion(within: .milliseconds(1))
        storage.write(Data("typed".utf8), to: "a.json")
        #expect(storage.isSaving)
        #expect(await storage.finish(within: .milliseconds(1)) == "The disk or git needs longer than usual.")
        #expect(await storage.finish() == nil && !storage.isSaving && place.text("Data/a.json") == "typed")
    }
}
