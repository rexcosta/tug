import Foundation
import os
import Shared
import Testing
import TestSupport
import VersionedFolder
@testable import StorageFeature

@MainActor @Suite(.oneAtATime) struct FolderMoveTests {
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
    @Test(arguments: ["Large Files (moving)", "Data (moving)", "Data"]) func whatACrashLeftIsCompleted(last: String) async throws {
        try makeOldData()
        try FileManager.default.createDirectory(at: place.url, withIntermediateDirectories: true)
        if last == "Data" { try FileManager.default.copyItem(at: place.home("Data"), to: place.file("Data")) } else { try write("half", to: place.file("\(last)/x")) }
        if last != "Large Files (moving)" { try FileManager.default.copyItem(at: place.home("Large Files"), to: place.file("Large Files")) }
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

    /// With a Trash that failed and lost preferences, on a second Mac, or after Time Machine.
    @Test func aFolderInUseWithTheSameIDIsNoCopy() async throws {
        try makeOldData()
        try FileManager.default.createDirectory(at: place.url, withIntermediateDirectories: true)
        for name in ["Data", "Large Files"] { try FileManager.default.copyItem(at: place.home(name), to: place.file(name)) }
        try write("weeks of work", to: place.file("Data/\(note)/note.json"))
        let folder = place.choosing()
        #expect(await folder.use() == nil)
        guard case .hasData(_, _, oldStays: true) = folder.question else {
            Issue.record("\(String(describing: folder.question))")
            return
        }
        #expect(await folder.use(isSure: true)?.read("\(note)/note.json") == Data("weeks of work".utf8))
        #expect(contents(of: place.bin).isEmpty && isWhole(place.home("")))
    }

    /// The large files are in the Trash already, and Tug doesn't remember the place.
    @Test func aPowerCutBeforeThePreferencesLosesNothing() async throws {
        try makeOldData()
        try FileManager.default.createDirectory(at: place.url, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: place.home("Data"), to: place.file("Data"))
        try FileManager.default.moveItem(at: place.home("Large Files"), to: place.file("Large Files"))
        do { #expect(await place.choosing().use() != nil) }
        #expect(isWhole(place.url) && contents(of: place.home).isEmpty)
    }

    @Test func whatAnOlderTugWroteAfterAFailedTrashStays() async throws {
        try makeOldData()
        place.trashProblem.withLock { $0 = .fileWriteNoPermission }
        do { #expect(await place.choosing().use() != nil) }
        place.trashProblem.withLock { $0 = nil }
        try write("later", to: place.home("Data/b.json"))
        do { #expect(await place.choosing().open() != nil) }
        #expect(isWhole(place.home("")) && isWhole(place.url) && contents(of: place.bin).isEmpty)
    }

    @Test func afterAFailedTrashTheNextStartTriesAgain() async throws {
        try makeOldData()
        place.trashProblem.withLock { $0 = .fileWriteNoPermission }
        do { #expect(await place.choosing().use() != nil) }
        place.trashProblem.withLock { $0 = nil }
        #expect(isWhole(place.home("")))
        let other = try await VersionedFolder.open(place.home("Data"), settings: .init(history: nil, author: "Tug") { _, _ in "" })
        do { #expect(await place.choosing().open() != nil) }
        #expect(isWhole(place.home("")))
        await other.close()
        do { #expect(await place.choosing().open() != nil) }
        #expect(contents(of: place.home).isEmpty && isWhole(place.url))
    }

    /// The new folder was deleted after a Trash that failed. Then the original is the last one.
    @Test func theOriginalStaysWhenTheNewPlaceLacksIt() async throws {
        try makeOldData()
        place.trashProblem.withLock { $0 = .fileWriteNoPermission }
        do { #expect(await place.choosing().use() != nil) }
        place.trashProblem.withLock { $0 = nil }
        try FileManager.default.removeItem(at: place.file("Large Files"))
        do { #expect(await place.choosing().open() != nil) }
        #expect(isWhole(place.home("")))
    }

    @Test func afterAFailedMoveTheScreenSaysWhereTheDataIs() async throws {
        try makeOldData()
        place.beforeEachStep = { throw CocoaError(.fileWriteOutOfSpace) }
        let folder = place.choosing()
        #expect(await folder.use() == nil)
        let text = try #require(FolderScreen(of: folder)?.text)
        #expect(!text.contains("keeps your data in") && text.contains("The data that Tug had stays where it was."))
    }

    @Test func aLinkToTheOldPlaceIsNoNewPlace() async throws {
        try makeOldData()
        try FileManager.default.createDirectory(at: place.url, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: place.file("Data"), withDestinationURL: place.home("Data"))
        let folder = place.choosing()
        for isSure in [false, true] {
            #expect(await folder.use(isSure: isSure) == nil)
            #expect(folder.problem != nil && isWhole(place.home("")) && contents(of: place.bin).isEmpty)
        }
    }

    @Test(arguments: ["Data", "Large Files"]) func aDiskOfTheOldDataThatIsNotConnectedKeepsTugClosed(name: String) async throws {
        try makeOldData()
        let disk = place.bin.appending(path: "disk"), away = place.bin.appending(path: "away")
        try FileManager.default.moveItem(at: place.home(name), to: away)
        try FileManager.default.createSymbolicLink(at: place.home(name), withDestinationURL: disk)
        let folder = place.choosing()
        #expect(await folder.use() == nil)
        #expect(folder.problem != nil && contents(of: place.url).isEmpty)
        try FileManager.default.moveItem(at: away, to: disk)
        #expect(await folder.use() != nil && isWhole(place.url))
    }

    @Test func aRepositoryOfThePersonStays() async throws {
        try makeOldData()
        try write("their commits", to: place.file("Data/.git/objects/x.pack"))
        let folder = place.choosing()
        #expect(await folder.use() == nil)
        #expect(folder.question == .taken(place.url) && place.text("Data/.git/objects/x.pack") == "their commits")
    }

    @Test func filesThatComeDuringTheCopyStay() async throws {
        try makeOldData()
        let theirs = place.file("Data/theirs.txt")
        place.afterCopy = { _ in try write("theirs", to: theirs) }
        let folder = place.choosing()
        #expect(await folder.use() == nil)
        #expect(folder.question == .taken(place.url) && place.text("Data/theirs.txt") == "theirs" && isWhole(place.home("")))
    }

    /// A `Data` without its large files would look complete.
    @Test func dataGetsItsNameLast() async throws {
        try makeOldData()
        let theirs = place.file("Large Files/theirs.mov")
        place.afterCopy = { _ in try write("theirs", to: theirs) }
        #expect(await place.choosing().use() == nil)
        #expect(contents(of: place.url) == ["Large Files"] && isWhole(place.home("")))
    }

    /// `home` is in there, and its data would be its own copy.
    @Test func theFolderAboveTheOldPlaceIsNoNewPlace() async throws {
        let support = try temporaryFolder(), home = support.appending(path: "Tug")
        try write("x", to: support.appending(path: "Other/x.txt"))
        try write("note", to: home.appending(path: "Data/a.json"))
        let folder = DataFolder(
            home: home, usual: place.url, preferences: place.preferences, keepsHistory: false, trash: { _ in Issue.record("Trash") }, isOtherTugOpen: { false }
        )
        #expect(await folder.use(support) == nil)
        #expect(folder.problem != nil && FileManager.default.fileExists(atPath: home.appending(path: "Data/a.json").path))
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
        #expect(folder.question == .startsEmpty(other, canPutBack: false) && folder.problem == nil && !FileManager.default.fileExists(atPath: other.path))
        #expect(await folder.use(other, isSure: true) != nil && folder.place?.path == other.path)
    }

    @Test func aMarkThatIsMissingIsWrittenAgainWithTheSameID() async throws {
        do { await place.choosing().use()?.write(Data("1".utf8), to: "a.json") }
        let id = try #require(place.id)
        await until { place.text("Data/a.json") == "1" }
        try FileManager.default.removeItem(at: place.file("Data/tug.json"))
        let folder = place.choosing()
        #expect(await folder.open() == nil)
        #expect(folder.question == .incomplete(place.url) && !folder.canPutBack && place.id == nil)
        do { #expect(await folder.useAsItIs()?.read("a.json") != nil) }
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
