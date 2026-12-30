import Foundation
import os
import Shared
import Testing
import TestSupport
@testable import StorageFeature

@MainActor @Suite struct FolderMoveTests {
    private let place: Place
    private let note = "Notes/6F9619FF-8B86-D011-B42D-00C04FC964FF"

    /// As stage 3 left it: with a note that has a small and a large attachment.
    private func makeOldData(id: String = "11111111-8B86-D011-B42D-00C04FC964FF") throws {
        try write(#"{"format":1,"id":"\#(id)"}"#, to: place.home("Data/tug.json"))
        try write("note", to: place.home("Data/\(note)/note.json"))
        try write("video 3F09A1.mov\n", to: place.home("Data/\(note)/attachments/video.mov (large file).txt"))
        try write("large", to: place.home("Large Files/video 3F09A1.mov"))
    }

    private func isWhole(_ folder: URL) -> Bool {
        let files = ["Data/tug.json", "Data/\(note)/note.json", "Data/\(note)/attachments/video.mov (large file).txt", "Large Files/video 3F09A1.mov"]
        return files.allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
    }

    @Test func nothingIsTouchedBeforeTheChoice() async throws {
        try makeOldData()
        let folder = place.choosing()
        #expect(await folder.open() == nil)
        #expect(folder.question == .place && folder.problem == nil && !folder.isOpening)
        #expect(contents(of: place.url).isEmpty && contents(of: place.home) == ["Data", "Large Files"] && contents(of: place.bin).isEmpty)
    }

    @Test func allDataMovesToTheChosenPlace() async throws {
        try makeOldData()
        try write(#"{"text":"older"}"#, to: place.home("Notes/22222222-8B86-D011-B42D-00C04FC964FF/note.json"))
        place.preferences.set(["cli": ["cli/cli"]], forKey: "pins")
        do {
            let storage = try #require(await place.choosing().use())
            #expect(storage.names(in: "Notes").count == 2 && storage.read("github.json") != nil)
            #expect(storage.url(of: "\(note)/attachments/video.mov") == place.file("Large Files/video 3F09A1.mov"))
            #expect(await storage.finish() == nil)
        }
        #expect(isWhole(place.url) && place.id == "11111111-8B86-D011-B42D-00C04FC964FF")
        #expect(contents(of: place.home).isEmpty && contents(of: place.bin) == ["Data", "Large Files", "Notes"])
        #expect(place.preferences.object(forKey: "pins") == nil)
        let folder = place.choosing()
        #expect(await folder.open()?.names(in: "Notes").count == 2 && folder.question == nil && folder.place?.path == place.url.path)
    }

    @Test func theFirstStartOfAllMakesTheFolder() async throws {
        do { #expect(await place.choosing().use() != nil) }
        #expect(contents(of: place.url) == ["Data"] && contents(of: place.home).isEmpty)
        #expect(await place.choosing().open() != nil)
    }

    /// At every step: the old data is whole, or the new one is, and nothing calls itself `Data` with only a part in it.
    @Test func aMoveThatStopsAnywhereLosesNothing() async throws {
        for step in 1...20 {
            let place = try Place()
            let other = FolderMoveTests(place)
            try other.makeOldData()
            let left = OSAllocatedUnfairLock(initialState: step)
            place.beforeEachStep = { if left.withLock({ $0 -= 1; return $0 == 0 }) { throw CocoaError(.fileWriteOutOfSpace) } }
            do {
                let folder = place.choosing()
                let isOpen = await folder.use() != nil
                #expect(isOpen == (folder.problem == nil), "step \(step)")
            }
            #expect(other.isWhole(place.home("")) || other.isWhole(place.url), "step \(step)")
            let hasAll = contents(of: place.url).contains("Data") == false || place.text("Data/\(note)/note.json") == "note"
            #expect(hasAll, "step \(step)")
            let isDone = left.withLock { $0 > 0 }

            place.beforeEachStep = {}
            do {
                let folder = place.choosing()
                var storage = await folder.open()
                if storage == nil { storage = await folder.use() }
                #expect(storage?.names(in: "Notes").count == 1 && folder.question == nil, "step \(step)")
            }
            #expect(other.isWhole(place.url) && contents(of: place.url) == ["Data", "Large Files"] && contents(of: place.home).isEmpty, "step \(step)")
            if isDone { return #expect(step > 4) }
        }
        Issue.record("It never went through.")
    }

    private init(_ place: Place) { self.place = place }
    init() { place = try! Place() }

    /// Tug ended while it copied, or between the two names.
    @Test(arguments: [["Data (moving)"], ["Data", "Large Files (moving)"]]) func whatACrashLeftIsMadeAnew(left: [String]) async throws {
        try makeOldData()
        try write(#"{"format":1,"id":"11111111-8B86-D011-B42D-00C04FC964FF"}"#, to: place.file("\(left[0])/tug.json"))
        if left.count > 1 { try write("half", to: place.file("\(left[1])/video 3F09A1.mov")) }
        do { #expect(await place.choosing().use()?.names(in: "Notes").count == 1) }
        #expect(isWhole(place.url) && contents(of: place.url) == ["Data", "Large Files"] && place.text("Large Files/video 3F09A1.mov") == "large")
    }

    /// Someone moved the data by hand, and left a link. It has the same ID, and is no copy.
    @Test func dataThatTheOldPlaceLinksToIsNotTakenForACopy() async throws {
        try makeOldData()
        try FileManager.default.createDirectory(at: place.url, withIntermediateDirectories: true)
        for name in ["Data", "Large Files"] {
            try FileManager.default.moveItem(at: place.home(name), to: place.file(name))
            try FileManager.default.createSymbolicLink(at: place.home(name), withDestinationURL: place.file(name))
        }
        do { #expect(await place.choosing().use()?.names(in: "Notes").count == 1) }
        #expect(isWhole(place.url) && contents(of: place.home).isEmpty)
    }

    @Test func aCopyThatIsDifferentIsNotUsed() async throws {
        try makeOldData()
        place.afterCopy = { copy in
            let text = copy.appending(path: "tug.json")
            if FileManager.default.fileExists(atPath: text.path) { try write("{}", to: text) }
        }
        let folder = place.choosing()
        #expect(await folder.use() == nil)
        #expect(folder.problem == .failed("The copy of “Data” is different from the original. Your data is still in its old place."))
        #expect(isWhole(place.home("")) && contents(of: place.url).isEmpty)
    }

    @Test func dataThatIsThereIsUsedAfterASecondClick() async throws {
        try makeOldData()
        try write(#"{"format":1,"id":"33333333-8B86-D011-B42D-00C04FC964FF"}"#, to: place.file("Data/tug.json"))
        try write("theirs", to: place.file("Data/actions.json"))
        let folder = place.choosing()
        #expect(await folder.use() == nil)
        guard case .hasData(place.url, _, oldStays: true) = folder.question else {
            Issue.record("\(String(describing: folder.question))")
            return
        }
        #expect(contents(of: place.url) == ["Data"] && place.preferences.object(forKey: "folder") == nil)
        #expect(await folder.use(place.url, isSure: true)?.read("actions.json") == Data("theirs".utf8))
        #expect(isWhole(place.home("")) && folder.question == nil)
    }

    @Test func dataOfSomeoneElseStays() async throws {
        try makeOldData()
        try write("theirs", to: place.file("Data/x.txt"))
        let folder = place.choosing()
        #expect(await folder.use() == nil)
        #expect(folder.question == .taken(place.url) && contents(of: place.file("Data")) == ["x.txt"] && isWhole(place.home("")))
        // Also with a second click.
        #expect(await folder.use(isSure: true) == nil)
        #expect(folder.question == .taken(place.url) && contents(of: place.url) == ["Data"])
    }

    @Test func aFolderWithoutRightsIsAProblemOfItsOwn() async throws {
        try FileManager.default.createDirectory(at: place.url, withIntermediateDirectories: true)
        try setRights(0o500, of: place.url)
        let folder = place.choosing()
        #expect(await folder.use() == nil)
        #expect(folder.problem == .noAccess)
        try setRights(0o700, of: place.url)
        #expect(await folder.use() != nil && folder.problem == nil)
    }

    /// One that starts empty would save over the real data when it comes back.
    @Test(arguments: [true, false]) func aFolderThatIsGoneOrEmptyKeepsItClosed(isGone: Bool) async throws {
        do { _ = await place.choosing().use() }
        try FileManager.default.removeItem(at: place.file("Data"))
        if !isGone { try write("", to: place.file("Data/.DS_Store")) }
        let folder = place.choosing()
        #expect(await folder.open() == nil)
        #expect(folder.problem == .notFound && contents(of: place.url) == (isGone ? [] : ["Data"]) && place.id == nil)
    }

    @Test func anotherFolderWithoutDataNeedsASecondClick() async throws {
        do { _ = await place.choosing().use() }
        try FileManager.default.removeItem(at: place.file("Data"))
        let folder = place.choosing(), other = place.bin.appending(path: "Other")
        #expect(await folder.open() == nil)
        #expect(await folder.use(other) == nil)
        #expect(folder.question == .startsEmpty(other) && folder.problem == nil && !FileManager.default.fileExists(atPath: other.path))
        #expect(await folder.use(other, isSure: true) != nil && folder.place?.path == other.path)
    }

    @Test func aMarkThatIsMissingIsWrittenAgainWithTheSameID() async throws {
        do { await place.choosing().use()?.write(Data("1".utf8), to: "a.json") }
        let id = try #require(place.id)
        await until { place.text("Data/a.json") == "1" }
        try FileManager.default.removeItem(at: place.file("Data/tug.json"))
        do { #expect(await place.choosing().open() != nil) }
        #expect(place.id == id)
    }

    /// Such as a backup of another Mac.
    @Test func anotherIDIsUsedFromThenOn() async throws {
        do { _ = await place.choosing().use() }
        try write(#"{"format":1,"id":"33333333-8B86-D011-B42D-00C04FC964FF"}"#, to: place.file("Data/tug.json"))
        do { #expect(await place.choosing().open() != nil) }
        #expect(place.preferences.dictionary(forKey: "folder") as? [String: String] == [
            "path": place.url.path, "id": "33333333-8B86-D011-B42D-00C04FC964FF",
        ])
    }

    @Test func whileAnotherTugHasTheOldFolderNothingMoves() async throws {
        try makeOldData()
        let folder = place.choosing()
        do {
            let other = DataFolder(home: place.home(""), usual: nil, preferences: nil, isOtherTugOpen: { false })
            let open = await other.open()
            #expect(open != nil)
            #expect(await folder.use() == nil)
            #expect(folder.problem == .inUse && contents(of: place.url).isEmpty)
            withExtendedLifetime(open) {}
        }
        #expect(await folder.use() != nil)
    }

    /// Its data is another one, and nobody looks at it anymore.
    @Test func whatAnOlderTugMakesInTheOldPlaceStaysThere() async throws {
        do { _ = await place.choosing().use() }
        try makeOldData()
        do { #expect(await place.choosing().open()?.names(in: "Notes") == []) }
        #expect(isWhole(place.home("")))
    }
}
