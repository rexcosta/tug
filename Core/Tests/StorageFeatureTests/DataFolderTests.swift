import Foundation
import Testing
import TestSupport
@testable import StorageFeature

@MainActor @Suite(.oneAtATime) struct DataFolderTests {
    private let place = try! Place()

    @Test func itAsksUnlessALaunchArgumentSaysWhere() async {
        let preferences = MemoryDefaults(), folder = DataFolder(preferences: preferences)
        #expect(folder.usual == .documentsDirectory.appending(path: "Tug", directoryHint: .isDirectory) && folder.place == nil)
        #expect(folder.home == .applicationSupportDirectory.appending(path: "Tug", directoryHint: .isDirectory))
        #expect(await folder.open() == nil && folder.question == .place)
        preferences.set("/tmp/other", forKey: "dataFolder")
        #expect(DataFolder(preferences: preferences).place?.path == "/tmp/other" && DataFolder(preferences: preferences).usual == nil)
    }

    @Test func theFirstStartMakesTheFolderAndMarksIt() async throws {
        do { _ = try await place.open() }
        let mark = try #require(place.text("Data/tug.json"))
        #expect(mark.wholeMatch(of: /\{\n  "format" : 2,\n  "id" : "[0-9A-F-]{36}"\n\}/) != nil)
        do { _ = try await place.open() }
        #expect(place.text("Data/tug.json") == mark && contents(of: place.url) == ["Data"])
    }

    /// So that an older Tug leaves it alone: that one would lose what this one saves.
    @Test func aFolderFromBeforeGetsTheNewNumber() async throws {
        let id = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
        try write(#"{"format":1,"id":"\#(id)","largeOver":5000000,"largeFiles":"apart"}"#, to: place.file("Data/tug.json"))
        let mark = "{\n  \"format\" : 2,\n  \"id\" : \"\(id)\",\n  \"largeFiles\" : \"apart\",\n  \"largeOver\" : 5000000\n}"
        do {
            let storage = try await place.open()
            #expect(place.text("Data/tug.json") == mark && storage.read("tug.json") == Data(mark.utf8))
            #expect(storage.largeFiles == LargeFileRule(over: 5_000_000, choice: .apart))
        }
        do { _ = try await place.open() }
        #expect(place.text("Data/tug.json") == mark)
    }

    @Test func onlyOneTugHasItOpen() async throws {
        let first = place.folder(), second = place.folder()
        var storage = await first.open()
        #expect(storage != nil && first.problem == nil)
        #expect(await second.open() == nil)
        #expect(second.problem == .inUse)
        storage = nil
        #expect(await second.open() != nil)
        #expect(second.problem == nil)
    }

    /// It would find the folder in use, by the first one.
    @Test func anotherTryMeanwhileDoesNothing() async throws {
        // It goes to the Trash while the folder opens.
        try write("x", to: place.file("Notes/x.txt"))
        let goOn = place.holdSteps(), folder = place.folder()
        let first = Task { await folder.open() }
        await until { folder.isOpening }
        #expect(await folder.open() == nil)
        #expect(folder.isOpening && folder.problem == nil)
        goOn()
        #expect(await first.value != nil)
        #expect(!folder.isOpening)
    }

    @Test func theFolderOfALaterTugStaysAsItIs() async throws {
        let mark = #"{"format":3,"id":7}"#
        try write(mark, to: place.file("Data/tug.json"))
        try write("old", to: place.file("Notes/x.txt"))
        let folder = place.folder()
        #expect(await folder.open() == nil)
        #expect(folder.problem == .newer && place.text("Data/tug.json") == mark && place.text("Notes/x.txt") == "old")
        // It isn't in use after that.
        try write(#"{"format":1,"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF"}"#, to: place.file("Data/tug.json"))
        #expect(await folder.open() != nil)
    }

    @Test(arguments: ["", "{}", "[1]", #"{"format":1}"#]) func aDamagedMarkIsNoNewFolder(mark: String) async throws {
        try write(mark, to: place.file("Data/tug.json"))
        let folder = place.folder()
        #expect(await folder.open() == nil)
        #expect(folder.problem == .failed("“tug.json” is damaged.") && place.text("Data/tug.json") == mark)
    }

    /// Otherwise a feature would start without its data, and save over it.
    @Test func aFileThatCanNotBeReadKeepsItClosed() async throws {
        try write("{}", to: place.file("Data/Notes/a/note.json"))
        try setRights(0, of: place.file("Data/Notes/a/note.json"))
        let folder = place.folder()
        #expect(await folder.open() == nil)
        #expect(folder.problem == .failed("“note.json”: Permission denied"))
        try setRights(0o600, of: place.file("Data/Notes/a/note.json"))
        #expect(await folder.open()?.names(in: "Notes") == ["a"])
    }

    @Test func withoutRightsItSaysSo() async throws {
        try FileManager.default.createDirectory(at: place.file("Data"), withIntermediateDirectories: true)
        try setRights(0, of: place.file("Data"))
        let folder = place.folder()
        #expect(await folder.open() == nil)
        #expect(folder.problem == .noAccess)
        try setRights(0o700, of: place.file("Data"))
    }
}
