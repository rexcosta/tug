import Foundation
import Shared
import Testing
import TestSupport
@testable import StorageFeature

@MainActor @Suite(.oneAtATime) struct FolderStorageTests {
    private let place = try! Place()
    private let sources = try! temporaryFolder()

    private func source(_ name: String, _ text: String = "data") throws -> URL {
        let file = sources.appending(path: name)
        try write(text, to: file)
        return file
    }

    @Test func whatIsWrittenIsReadAtOnceAndIsOnTheDiskLater() async throws {
        let storage = try await place.open()
        storage.write(Data("1".utf8), to: "Notes/a/note.json")
        #expect(storage.read("Notes/a/note.json") == Data("1".utf8) && place.text("Data/Notes/a/note.json") == nil)
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/Notes/a/note.json") == "1")
    }

    @Test func theLatestContentIsSaved() async throws {
        let storage = try await place.open()
        for number in 1...200 {
            storage.write(Data("\(number)".utf8), to: "a.json")
            if number.isMultiple(of: 50) { try await Task.sleep(for: .milliseconds(1)) }
        }
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/a.json") == "200")
    }

    @Test func theNextStartReadsWhatWasSaved() async throws {
        do {
            let storage = try await place.open()
            storage.write(Data("1".utf8), to: "Notes/a/note.json")
            _ = try await storage.copy(source("log.json", "{}"), to: "Notes/a/attachments/log.json")
            #expect(await storage.finish() == nil)
        }
        let next = try await place.open()
        #expect(next.read("Notes/a/note.json") == Data("1".utf8))
        #expect(next.names(in: "Notes") == ["a"] && next.names(in: "Notes/a") == ["attachments", "note.json"])
        // It could be huge.
        #expect(next.read("Notes/a/attachments/log.json") == nil && next.names(in: "Notes/a/attachments") == ["log.json"])
    }

    @Test func aFolderGoesToTheTrashAsOne() async throws {
        let storage = try await place.open()
        storage.write(Data("1".utf8), to: "Notes/a/note.json")
        storage.write(Data("2".utf8), to: "Notes/ab/note.json")
        _ = try await storage.copy(source("x.png"), to: "Notes/a/attachments/x.png")
        storage.remove("Notes/a")
        #expect(storage.read("Notes/a/note.json") == nil && storage.names(in: "Notes") == ["ab"])
        #expect(await storage.finish() == nil)
        #expect(contents(of: place.file("Data/Notes")) == ["ab"] && contents(of: place.bin) == ["a"])
        #expect(contents(of: place.bin.appending(path: "a")) == ["attachments", "note.json"])
    }

    /// A note that someone deletes right after typing has their last words there.
    @Test func whatIsRemovedIsInTheTrashWithItsLatestContent() async throws {
        let storage = try await place.open()
        for text in ["1", "2"] { storage.write(Data(text.utf8), to: "Notes/a/note.json") }
        storage.remove("Notes/a")
        #expect(storage.read("Notes/a/note.json") == nil && storage.names(in: "Notes").isEmpty)
        storage.write(Data("3".utf8), to: "Notes/a/note.json")
        #expect(await storage.finish() == nil)
        #expect(try String(contentsOf: place.bin.appending(path: "a/note.json"), encoding: .utf8) == "2")
        #expect(place.text("Data/Notes/a/note.json") == "3")
    }

    @Test func removingWhatIsNotThereDoesNothing() async throws {
        let storage = try await place.open()
        storage.remove("Notes/a")
        #expect(await storage.finish() == nil)
        #expect(contents(of: place.bin).isEmpty)
    }

    @Test func aCopyHasItsSizeAndIsInTheFolder() async throws {
        let storage = try await place.open()
        #expect(try await storage.copy(source("x.png", "12345"), to: "Notes/a/attachments/x.png") == 5)
        #expect(try String(contentsOf: storage.url(of: "Notes/a/attachments/x.png"), encoding: .utf8) == "12345")
        #expect(place.text("Data/Notes/a/attachments/x.png") == "12345" && storage.names(in: "Notes/a/attachments") == ["x.png"])
    }

    @Test func aLargeFileHasAFolderOfItsOwn() async throws {
        let video = sources.appending(path: "video.mov"), small = sources.appending(path: "small.mov")
        try makeFile(video, bytes: 10_000_001)
        try makeFile(small, bytes: 10_000_000)
        let paths = ["Notes/a/attachments/video.mov", "Notes/a/attachments/small.mov"]
        do {
            let storage = try await place.open()
            #expect(try await storage.copy(video, to: paths[0]) == 10_000_001)
            _ = try await storage.copy(small, to: paths[1])
            #expect(storage.url(of: paths[0]).deletingLastPathComponent().lastPathComponent == "Large Files")
            #expect(await storage.finish() == nil)
        }
        #expect(contents(of: place.file("Large Files")).count == 1)
        let next = try await place.open()
        #expect(next.names(in: "Notes/a/attachments") == ["small.mov", "video.mov"])
        #expect(next.url(of: paths[0]).path == place.file("Large Files/\(contents(of: place.file("Large Files"))[0])").path)
        #expect(next.url(of: paths[1]).path == place.file("Data/\(paths[1])").path)
    }

    @Test func whatIsRemovedAndWrittenAgainAtOnceIsThere() async throws {
        let storage = try await place.open()
        storage.write(Data("1".utf8), to: "a/b.json")
        storage.remove("a")
        storage.write(Data("2".utf8), to: "a/b.json")
        #expect(await storage.finish() == nil)
        #expect(storage.read("a/b.json") == Data("2".utf8) && place.text("Data/a/b.json") == "2")
    }

    /// The note removes a file, and gets another one with its name at once.
    @Test func aCopyWaitsForWhatHasToGo() async throws {
        let storage = try await place.open(), path = "Notes/a/attachments/x.png"
        _ = try await storage.copy(source("x.png", "old"), to: path)
        // The disk is still busy with these when the copy begins.
        for number in 1...30 { storage.write(Data("x".utf8), to: "\(number).json") }
        storage.remove(path)
        _ = try await storage.copy(source("x.png", "new"), to: path)
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/\(path)") == "new" && contents(of: place.bin) == ["x.png"])
    }

    @Test func aCopyThatFailsSaysWhy() async throws {
        let storage = try await place.open()
        await #expect(throws: StorageError(errorDescription: "“gone.txt”: No such file or directory")) {
            try await storage.copy(sources.appending(path: "gone.txt"), to: "Notes/a/attachments/gone.txt")
        }
        #expect(storage.names(in: "Notes") == [] && storage.problem == nil)
        await #expect(throws: StorageError(errorDescription: "A file here can’t have the name “.git”.")) {
            try await storage.copy(source(".git"), to: "Notes/a/attachments/.git")
        }
    }

    @Test func aFileThatIsSetAsideStaysInTheFolder() async throws {
        try write("{ not json", to: place.file("Data/actions.json"))
        do {
            let storage = try await place.open()
            storage.setAside("actions.json")
            #expect(storage.read("actions.json") == nil && storage.unreadable.count == 1)
            storage.write(Data("{}".utf8), to: "actions.json")
            #expect(await storage.finish() == nil)
        }
        let names = contents(of: place.file("Data"))
        #expect(names.count == 3 && names[0].wholeMatch(of: /actions \(unreadable \d{4}-\d\d-\d\d \d{6}\)\.json/) != nil)
        #expect(place.text("Data/\(names[0])") == "{ not json" && place.text("Data/actions.json") == "{}")
        // The next start says nothing more about it.
        #expect(try await place.open().unreadable.isEmpty)
    }

    // MARK: When the disk doesn't take something

    /// Otherwise the bar would name a file that isn't there, and the damaged one would be in the Trash.
    @Test func whatCanNotBeSetAsideStays() async throws {
        try write("{ not json", to: place.file("Data/actions.json"))
        let storage = try await place.open()
        // Nobody can write the new name, whatever second it has.
        let style = Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeSeparator: .omitted, timeZone: .current)
        let inTheWay = (0...30).map { second in
            let time = Date.now.addingTimeInterval(Double(second)).formatted(style.year().month().day().time(includingFractionalSeconds: false))
            return place.file("Data/actions (unreadable \(time)).json")
        }
        for file in inTheWay {
            try write("", to: file)
            try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: file.path)
        }
        storage.setAside("actions.json")
        #expect(await storage.finish() != nil)
        #expect(place.text("Data/actions.json") == "{ not json")
        for file in inTheWay {
            try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: file.path)
            try FileManager.default.removeItem(at: file)
        }
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/\(storage.unreadable[0])") == "{ not json" && place.text("Data/actions.json") == nil)
    }

    @Test func whatCanNotBeSavedStaysInMemoryAndHoldsUpNothingElse() async throws {
        let storage = try await place.open()
        storage.write(Data("1".utf8), to: "Notes/a/note.json")
        #expect(await storage.finish() == nil)
        try setRights(0o500, of: place.file("Data/Notes/a"))
        storage.write(Data("2".utf8), to: "Notes/a/note.json")
        storage.write(Data("b".utf8), to: "b.json")
        #expect(await storage.finish() == "“note.json”: Permission denied")
        #expect(storage.problem == "“note.json”: Permission denied")
        #expect(storage.read("Notes/a/note.json") == Data("2".utf8))
        #expect(place.text("Data/Notes/a/note.json") == "1" && place.text("Data/b.json") == "b")

        try setRights(0o700, of: place.file("Data/Notes/a"))
        storage.save()
        #expect(await storage.finish() == nil)
        #expect(storage.problem == nil && place.text("Data/Notes/a/note.json") == "2")
    }

    @Test(arguments: [true, false]) func itTriesAgainByItself(withAChange: Bool) async throws {
        let storage = try await place.open(retryDelay: withAChange ? .seconds(60) : .milliseconds(20))
        storage.write(Data("1".utf8), to: "Notes/a/note.json")
        #expect(await storage.finish() == nil)
        try setRights(0o500, of: place.file("Data/Notes/a"))
        storage.write(Data("2".utf8), to: "Notes/a/note.json")
        await until { storage.problem != nil }
        try setRights(0o700, of: place.file("Data/Notes/a"))
        if withAChange { storage.write(Data("b".utf8), to: "b.json") }
        await until { storage.problem == nil }
        #expect(storage.problem == nil && place.text("Data/Notes/a/note.json") == "2")
    }

    /// A new one would be empty at the next start.
    @Test func whenItsFolderIsGoneItMakesNoOther() async throws {
        let storage = try await place.open(), away = place.url.appending(path: "Away")
        storage.write(Data("1".utf8), to: "Notes/a/note.json")
        #expect(await storage.finish() == nil)
        try FileManager.default.moveItem(at: place.file("Data"), to: away)
        storage.write(Data("2".utf8), to: "Notes/a/note.json")
        #expect(await storage.finish() == "Its folder isn’t there." && contents(of: place.url) == ["Away"])
        try FileManager.default.moveItem(at: away, to: place.file("Data"))
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/Notes/a/note.json") == "2")
    }

    @Test func whatIsDeletedMeanwhileIsNoProblemAnymore() async throws {
        let storage = try await place.open()
        storage.write(Data("1".utf8), to: "Notes/a/note.json")
        #expect(await storage.finish() == nil)
        // As in Finder.
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: place.file("Data/Notes/a/note.json").path)
        storage.write(Data("2".utf8), to: "Notes/a/note.json")
        #expect(await storage.finish() == "“note.json”: Operation not permitted")
        storage.remove("Notes/a")
        #expect(await storage.finish() == nil)
        #expect(contents(of: place.file("Data/Notes")).isEmpty && contents(of: place.bin) == ["a"])
        // Nobody could delete the temporary folder otherwise.
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: place.bin.appending(path: "a/note.json").path)
    }

    /// As when Tug quits just while it tries again by itself.
    @Test func theLastTryComesAfterOneThatStillRuns() async throws {
        let storage = try await place.open()
        storage.write(Data("1".utf8), to: "a/b.json")
        #expect(await storage.finish() == nil)
        try setRights(0o500, of: place.file("Data/a"))
        storage.write(Data("2".utf8), to: "a/b.json")
        for number in 1...300 { storage.write(Data("x".utf8), to: "\(number).json") }
        await until { storage.problem != nil }
        #expect(place.text("Data/300.json") == nil)
        try setRights(0o700, of: place.file("Data/a"))
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/a/b.json") == "2" && place.text("Data/300.json") == "x")
    }

    /// The next try must not bring the old content back.
    @Test func whatIsWrittenAnewReplacesWhatFailed() async throws {
        let storage = try await place.open()
        storage.write(Data("1".utf8), to: "a/b.json")
        #expect(await storage.finish() == nil)
        try setRights(0o500, of: place.file("Data/a"))
        storage.write(Data("2".utf8), to: "a/b.json")
        // The disk is still busy with these when the folder is open again.
        for number in 1...300 { storage.write(Data("x".utf8), to: "\(number).json") }
        await until { storage.problem != nil }
        try setRights(0o700, of: place.file("Data/a"))
        storage.write(Data("3".utf8), to: "a/b.json")
        await until { storage.problem == nil }
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/a/b.json") == "3")
    }

    /// Whatever is written last has to be there in the end.
    @Test func theOrderStaysWhileNothingWorks() async throws {
        let storage = try await place.open()
        storage.write(Data("1".utf8), to: "a/b.json")
        #expect(await storage.finish() == nil)
        try setRights(0o500, of: place.file("Data/a"))
        storage.write(Data("2".utf8), to: "a/b.json")
        #expect(await storage.finish() != nil)
        storage.remove("a/b.json")
        storage.write(Data("3".utf8), to: "a/b.json")
        #expect(await storage.finish() != nil)
        try setRights(0o700, of: place.file("Data/a"))
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/a/b.json") == "3")
    }

    /// Otherwise the next try to remove it would take the new one away.
    @Test(arguments: ["a/b.json", "a"]) func whatIsWrittenAgainWaitsForTheRemoval(removed: String) async throws {
        let storage = try await place.open(), other = removed + "c"
        storage.write(Data("old".utf8), to: "a/b.json")
        #expect(await storage.finish() == nil)
        place.trashProblem.withLock { $0 = .fileWriteUnknown }
        storage.remove(removed)
        #expect(await storage.finish() != nil)
        storage.write(Data("new".utf8), to: "a/b.json")
        storage.write(Data("other".utf8), to: other)
        #expect(await storage.finish() != nil)
        #expect(storage.read("a/b.json") == Data("new".utf8) && place.text("Data/\(other)") == "other")
        await #expect(throws: StorageError.self) { try await storage.copy(source("x.png"), to: "a/b.json") }

        place.trashProblem.withLock { $0 = nil }
        storage.save()
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/a/b.json") == "new" && contents(of: place.bin).count == 1)
    }

    /// For the disk, both names are the same. The next try to remove the old file would take the new one away.
    @Test(arguments: [["X.png", "x.png"], ["x.png", "X.png"]]) func aNameThatDiffersOnlyInItsCapitalsWaitsToo(names: [String]) async throws {
        let storage = try await place.open(), old = "a/\(names[0])", new = "a/\(names[1])"
        _ = try await storage.copy(source("old", "old"), to: old)
        place.trashProblem.withLock { $0 = .fileWriteUnknown }
        storage.remove(old)
        #expect(await storage.finish() != nil)
        await #expect(throws: StorageError.self) { try await storage.copy(source("new", "new"), to: new) }

        place.trashProblem.withLock { $0 = nil }
        #expect(await storage.finish() == nil)
        _ = try await storage.copy(source("new", "new"), to: new)
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/\(new)") == "new" && contents(of: place.bin) == [names[0]])
    }
}
