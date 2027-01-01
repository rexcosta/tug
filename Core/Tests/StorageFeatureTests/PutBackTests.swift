import Foundation
import Shared
import Testing
import TestSupport
@testable import StorageFeature

/// With the real git.
@MainActor @Suite(.oneAtATime) struct PutBackTests {
    private let place = try! Place(keepsHistory: true)
    private let note = "Notes/6F9619FF-8B86-D011-B42D-00C04FC964FF"

    /// A folder with two files and their version, which was deleted then.
    private func makeAndDelete(emptiedFirst: Bool = false) async throws {
        let storage = try #require(await place.choosing().use())
        storage.write(Data("text".utf8), to: "\(note)/note.json")
        storage.write(Data("[]".utf8), to: "reminders.json")
        #expect(await storage.finish() == nil)
        await storage.makeLastVersion(within: patience)
        if emptiedFirst {
            for name in contents(of: place.file("Data")) where name != ".git" { try FileManager.default.removeItem(at: place.file("Data/\(name)")) }
            await storage.makeLastVersion(within: patience)
        }
        try FileManager.default.removeItem(at: place.file("Data"))
    }

    @Test(arguments: [false, true]) func theNewestVersionWithDataComesBack(emptiedFirst: Bool) async throws {
        try await makeAndDelete(emptiedFirst: emptiedFirst)
        let id = place.preferences.dictionary(forKey: "folder")?["id"] as? String
        do {
            let folder = place.choosing()
            #expect(await folder.open() == nil)
            #expect(folder.problem == .notFound && folder.canPutBack && FolderScreen(of: folder)?.buttons.first == .putBack)
            let storage = await folder.putBack()
            #expect(storage?.read("\(note)/note.json") == Data("text".utf8) && storage?.read("reminders.json") != nil)
            #expect(folder.problem == nil && !folder.canPutBack && place.id == id && contents(of: place.url) == ["Data"])
        }
        #expect(await place.choosing().open()?.names(in: "Notes").count == 1)
    }

    @Test func withoutAHistoryOrADiskThereIsNothingToPutBack() async throws {
        try await makeAndDelete()
        let away = place.bin.appending(path: "away")
        for item in [place.home("History"), place.url.deletingLastPathComponent()] {
            try FileManager.default.moveItem(at: item, to: away)
            let folder = place.choosing()
            #expect(await folder.open() == nil)
            #expect(folder.problem == .notFound && !folder.canPutBack && FolderScreen(of: folder)?.buttons.contains(.putBack) == false)
            try FileManager.default.moveItem(at: away, to: item)
        }
    }

    /// Someone emptied the folder while Tug was open, and Tug saved one more file. Without a word, the notes would be gone.
    @Test func aFolderThatWasEmptiedIsNotTakenForTheWhole() async throws {
        do {
            let storage = try #require(await place.choosing().use())
            storage.write(Data("text".utf8), to: "\(note)/note.json")
            _ = await storage.finish()
            await storage.makeLastVersion(within: patience)
            for name in contents(of: place.file("Data")) where name != ".git" { try FileManager.default.removeItem(at: place.file("Data/\(name)")) }
            storage.write(Data("[]".utf8), to: "news-read.json")
            #expect(await storage.finish() == nil)
            await storage.makeLastVersion(within: patience)
        }
        let folder = place.choosing()
        #expect(await folder.open() == nil)
        #expect(folder.question == .incomplete(place.url) && FolderScreen(of: folder)?.buttons.contains(.putBack) == true)
        #expect(await folder.putBack()?.read("\(note)/note.json") == Data("text".utf8))
        // What was there stays too.
        let other = try #require(contents(of: place.url).first { $0.hasPrefix("Data (replaced ") })
        #expect(place.text("\(other)/news-read.json") == "[]" && folder.question == nil)
    }

    @Test func aVersionWithADamagedMarkIsSkipped() async throws {
        do {
            let storage = try #require(await place.choosing().use())
            storage.write(Data("text".utf8), to: "\(note)/note.json")
            _ = await storage.finish()
            await storage.makeLastVersion(within: patience)
            try write("{", to: place.file("Data/tug.json"))
            await storage.makeLastVersion(within: patience)
        }
        try FileManager.default.removeItem(at: place.file("Data"))
        let folder = place.choosing()
        #expect(await folder.open() == nil)
        #expect(await folder.putBack()?.read("\(note)/note.json") != nil)
    }

    @Test func versionsWithoutAMarkAreNotTakenForTheData() async throws {
        do {
            let storage = try #require(await place.choosing().use())
            storage.write(Data("1".utf8), to: "a.json")
            #expect(await storage.finish() == nil)
            try FileManager.default.removeItem(at: place.file("Data/tug.json"))
            await storage.makeLastVersion(within: patience)
        }
        try FileManager.default.removeItem(at: place.file("Data"))
        let folder = place.choosing()
        #expect(await folder.open() == nil)
        #expect(await folder.putBack() == nil)
        #expect(folder.problem == .failed("The older versions have no data of Tug.") && contents(of: place.url).isEmpty)
    }

    /// One with only a part would look as if the rest were deleted.
    @Test func whatCanNotBePutBackLeavesNoFolder() async throws {
        try await makeAndDelete()
        let history = try #require(contents(of: place.home("History")).first)
        try FileManager.default.removeItem(at: place.home("History/\(history)/objects"))
        try FileManager.default.createDirectory(at: place.home("History/\(history)/objects"), withIntermediateDirectories: true)
        let folder = place.choosing()
        #expect(await folder.open() == nil)
        #expect(await folder.putBack() == nil)
        guard case .failed = folder.problem else {
            Issue.record("\(String(describing: folder.problem))")
            return
        }
        #expect(contents(of: place.url).isEmpty)
        #expect(await place.choosing().open() == nil)
    }

    /// The disk was connected again after the screen came.
    @Test func dataThatIsThereAgainIsNotReplaced() async throws {
        do { await place.choosing().use()?.write(Data("1".utf8), to: "a.json") }
        await until { place.text("Data/a.json") == "1" }
        let away = place.bin.appending(path: "away")
        try FileManager.default.moveItem(at: place.file("Data"), to: away)
        let folder = place.choosing()
        #expect(await folder.open() == nil)
        try FileManager.default.moveItem(at: away, to: place.file("Data"))
        #expect(await folder.putBack()?.read("a.json") == Data("1".utf8))
    }

    @Test func aDiskThatComesBackGetsWhatWasTyped() async throws {
        let storage = try #require(await place.choosing().use())
        storage.write(Data("1".utf8), to: "a.json")
        #expect(await storage.finish() == nil)
        let away = place.bin.appending(path: "away"), picture = place.bin.appending(path: "x.png")
        try write("picture", to: picture)
        try FileManager.default.moveItem(at: place.file("Data"), to: away)
        storage.write(Data("2".utf8), to: "a.json")
        #expect(await storage.finish() != nil)
        try FileManager.default.moveItem(at: away, to: place.file("Data"))
        #expect(await storage.finish() == nil && storage.problem == nil && place.text("Data/a.json") == "2")
        _ = try await storage.copy(picture, to: "\(note)/attachments/x.png")
        await storage.makeLastVersion(within: patience)
        let git = place.home("History/\(try #require(place.id)).git")
        #expect(try place.git(in: git, "show", "HEAD:a.json") == "2")
    }

    @Test func anotherFolderInItsPlaceGetsNothing() async throws {
        let storage = try #require(await place.choosing().use())
        #expect(await storage.finish() == nil)
        try FileManager.default.moveItem(at: place.file("Data"), to: place.bin.appending(path: "away"))
        storage.write(Data("2".utf8), to: "a.json")
        try write(#"{"format":1,"id":"33333333-8B86-D011-B42D-00C04FC964FF"}"#, to: place.file("Data/tug.json"))
        #expect(await storage.finish() != nil && storage.problem != nil && contents(of: place.file("Data")) == ["tug.json"])
    }
}
