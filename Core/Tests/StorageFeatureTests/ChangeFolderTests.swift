import Foundation
import os
import Shared
import Testing
import TestSupport
import VersionedFolder
@testable import StorageFeature

/// Moving from a folder that the person chose to another one. `FolderMoveTests` has the first move, out of Application Support.
@MainActor @Suite(.oneAtATime) struct ChangeFolderTests {
    private let place: Place
    private let other: URL
    private static let id = "11111111-8B86-D011-B42D-00C04FC964FF"

    init() throws { try self.init(keepsHistory: false) }
    private init(keepsHistory: Bool) throws {
        place = try Place(keepsHistory: keepsHistory)
        other = try temporaryFolder().appending(path: "Other", directoryHint: .isDirectory)
    }

    /// Tug knows the folder at `place.url`. It has a note with a large attachment, and next to it a screenshot.
    private func makeData() async throws {
        try write(#"{"format":1,"id":"\#(Self.id)"}"#, to: place.file("Data/tug.json"))
        try write("note", to: place.file("Data/Notes/a/note.json"))
        try write("video 3F09A1.mov\n", to: place.file("Data/Notes/a/attachments/video.mov (large file).txt"))
        try write("large", to: place.file("Large Files/video 3F09A1.mov"))
        try write("shot", to: place.file("Captures/shot.png"))
        #expect(await place.choosing().use(isSure: true) != nil)
    }

    private func isWhole(_ folder: URL) -> Bool {
        let files = ["Data/tug.json", "Data/Notes/a/note.json", "Data/Notes/a/attachments/video.mov (large file).txt", "Large Files/video 3F09A1.mov"]
        return files.allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
    }

    /// The click, and then a new start.
    private func start(planning step: NextStep) async throws -> (folder: DataFolder, storage: FolderStorage?) {
        do {
            let folder = place.choosing()
            _ = try #require(await folder.open())
            try folder.plan(step)
        }
        let folder = place.choosing()
        return (folder, await folder.open())
    }

    // MARK: Moving

    @Test func theNextStartHasTheDataInTheNewPlace() async throws {
        try await makeData()
        do {
            let folder = place.choosing()
            _ = try #require(await folder.open())
            #expect(await folder.change(to: other) == .move(other))
            #expect(!FileManager.default.fileExists(atPath: other.path))
        }
        do {
            let (folder, storage) = try await start(planning: .move(to: other))
            #expect(storage?.read("Notes/a/note.json") == Data("note".utf8) && folder.stepProblem == nil && folder.place?.path == other.path)
            #expect(storage?.url(of: "Notes/a/attachments/video.mov").path == other.appending(path: "Large Files/video 3F09A1.mov").path)
        }
        #expect(isWhole(other) && contents(of: place.url) == ["Captures"] && contents(of: place.bin) == ["Data", "Large Files"])
        #expect(contents(of: other) == ["Data", "Large Files"] && !contents(of: place.home).contains("next.json"))
        let folder = place.choosing()
        #expect(await folder.open() != nil && folder.place?.path == other.path)
    }

    @Test func theHistoryGoesAlong() async throws {
        let test = try ChangeFolderTests(keepsHistory: true)
        do {
            let storage = try #require(await test.place.choosing().use())
            storage.write(Data("1".utf8), to: "actions.json")
            _ = try await storage.versions()
            storage.write(Data("2".utf8), to: "actions.json")
            #expect(try await storage.versions().count == 2)
        }
        let (folder, storage) = try await test.start(planning: .move(to: test.other))
        #expect(try await storage?.versions().count == 2 && folder.stepProblem == nil)
        let older = try #require(try await storage?.versions().last)
        #expect(older.title == "The first version")
    }

    @Test func aMoveThatStopsAnywhereLosesNothing() async throws {
        for step in 1...20 {
            let test = try ChangeFolderTests(), place = test.place
            try await test.makeData()
            let left = OSAllocatedUnfairLock(initialState: step)
            do {
                let folder = place.choosing()
                _ = try #require(await folder.open())
                try folder.plan(.move(to: test.other))
            }
            place.beforeEachStep = { if left.withLock({ $0 -= 1; return $0 == 0 }) { throw CocoaError(.fileWriteOutOfSpace) } }
            do {
                let folder = place.choosing(), storage = await folder.open()
                #expect(storage?.read("Notes/a/note.json") != nil, "step \(step)")
                // In the new place, there can be a word about the original.
                #expect((folder.stepProblem?.hasPrefix("Tug couldn’t use") == true) == (folder.place?.path == place.url.path), "step \(step)")
            }
            #expect(test.isWhole(place.url) || test.isWhole(test.other), "step \(step)")
            #expect(!contents(of: test.other).contains { $0.hasSuffix("(moving)") }, "step \(step)")
            let isDone = left.withLock { $0 > 0 }

            place.beforeEachStep = {}
            if place.choosing().place?.path != test.other.path { _ = try await test.start(planning: .move(to: test.other)) }
            do { #expect(await place.choosing().open() != nil, "step \(step)") }
            #expect(test.isWhole(test.other) && contents(of: place.url) == ["Captures"], "step \(step)")
            if isDone { return #expect(step > 4) }
        }
        Issue.record("It never went through.")
    }

    @Test func whatACrashLeftGoesAndTheOldFolderOpens() async throws {
        try await makeData()
        try write("half", to: other.appending(path: "Data (moving)/x"))
        try write("theirs", to: other.appending(path: "x.txt"))
        try Plan(step: .move(to: other), folder: #require(UUID(uuidString: Self.id)), isStarted: true).save(in: place.home)
        do {
            let folder = place.choosing(), storage = await folder.open()
            #expect(storage != nil && folder.stepProblem != nil && folder.place?.path == place.url.path)
        }
        #expect(isWhole(place.url) && contents(of: other) == ["x.txt"] && !contents(of: place.home).contains("next.json"))
    }

    /// Tug remembered the new place already.
    @Test func aCrashAtTheVeryEndIsNoProblem() async throws {
        try await makeData()
        _ = try await start(planning: .move(to: other))
        try Plan(step: .move(to: other), folder: #require(UUID(uuidString: Self.id)), isStarted: true).save(in: place.home)
        let folder = place.choosing()
        #expect(await folder.open() != nil && folder.stepProblem == nil && folder.place?.path == other.path && isWhole(other))
    }

    /// The large files are in the Trash already, and Tug doesn't remember the new place.
    @Test func aPowerCutAtTheEndLosesNothing() async throws {
        try await makeData()
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: place.file("Data"), to: other.appending(path: "Data"))
        try FileManager.default.moveItem(at: place.file("Large Files"), to: other.appending(path: "Large Files"))
        try Plan(step: .move(to: other), folder: #require(UUID(uuidString: Self.id)), isStarted: true).save(in: place.home)
        let folder = place.choosing()
        #expect(await folder.open() != nil && folder.stepProblem == nil && folder.place?.path == other.path)
        #expect(isWhole(other) && contents(of: place.url) == ["Captures"])
    }

    /// All of the original is in the Trash.
    @Test func aPowerCutAfterTheTrashLosesNothing() async throws {
        try await makeData()
        for name in ["Data", "Large Files"] {
            try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: place.file(name), to: other.appending(path: name))
        }
        try Plan(step: .move(to: other), folder: #require(UUID(uuidString: Self.id)), isStarted: true).save(in: place.home)
        let folder = place.choosing()
        #expect(await folder.open()?.read("Notes/a/note.json") != nil && folder.stepProblem == nil && folder.place?.path == other.path)
        #expect(isWhole(other) && !contents(of: place.home).contains("next.json"))
    }

    /// As without git: then nothing else makes the folder in Application Support.
    @Test func aPlanNeedsNoFolderForIt() async throws {
        try await makeData()
        try FileManager.default.removeItem(at: place.home)
        #expect(try await start(planning: .move(to: other)).folder.place?.path == other.path)
    }

    /// `Large Files` had its name already. It would keep the person from choosing the same folder again.
    @Test func aMoveThatFailsAtTheEndLeavesNothing() async throws {
        try await makeData()
        let theirs = other.appending(path: "Data/theirs.txt")
        place.afterCopy = { copy in if copy.lastPathComponent == "Large Files (moving)" { try write("theirs", to: theirs) } }
        let (folder, storage) = try await start(planning: .move(to: other))
        #expect(storage != nil && folder.stepProblem != nil && isWhole(place.url))
        #expect(contents(of: other) == ["Data"] && contents(of: other.appending(path: "Data")) == ["theirs.txt"])
    }

    /// The Trash didn't work, and then the disk with the original was away.
    @Test func anOriginalOnADiskThatIsAwayGoesLater() async throws {
        try await makeData()
        place.trashProblem.withLock { $0 = .fileWriteNoPermission }
        do {
            let folder = try await start(planning: .move(to: other)).folder
            #expect(folder.stepProblem?.contains("couldn’t put the original") == true)
        }
        place.trashProblem.withLock { $0 = nil }
        let away = place.bin.appending(path: "away")
        try FileManager.default.moveItem(at: place.url, to: away)
        do { #expect(await place.choosing().open() != nil) }
        try FileManager.default.moveItem(at: away, to: place.url)
        do { #expect(await place.choosing().open() != nil) }
        #expect(contents(of: place.url) == ["Captures"] && isWhole(other))
    }

    /// The copy would copy itself, again and again.
    @Test func aFolderInsideTheDataIsRefusedAlsoBehindALink() async throws {
        try await makeData()
        let big = try temporaryFolder().appending(path: "big")
        try FileManager.default.moveItem(at: place.file("Large Files"), to: big)
        try FileManager.default.createSymbolicLink(at: place.file("Large Files"), withDestinationURL: big)
        do {
            let folder = place.choosing()
            _ = try #require(await folder.open())
            guard case .failed = await folder.change(to: big.appending(path: "New")) else {
                Issue.record("Not refused")
                return
            }
        }
        let folder = try await start(planning: .move(to: big.appending(path: "New"))).folder
        #expect(folder.stepProblem != nil && folder.place?.path == place.url.path && !FileManager.default.fileExists(atPath: big.appending(path: "New").path))
    }

    @Test func aCopyThatIsDifferentIsNotUsed() async throws {
        try await makeData()
        place.afterCopy = { copy in
            let text = copy.appending(path: "tug.json")
            if FileManager.default.fileExists(atPath: text.path) { try write("{}", to: text) }
        }
        let (folder, storage) = try await start(planning: .move(to: other))
        #expect(storage != nil && folder.stepProblem?.contains("is different from the original") == true && folder.place?.path == place.url.path)
        #expect(isWhole(place.url) && contents(of: other).isEmpty && contents(of: place.bin).isEmpty)
    }

    @Test func filesThatComeDuringTheCopyStay() async throws {
        try await makeData()
        let theirs = other.appending(path: "Data/theirs.txt")
        place.afterCopy = { _ in try write("theirs", to: theirs) }
        let (folder, storage) = try await start(planning: .move(to: other))
        #expect(storage != nil && folder.stepProblem != nil && FileManager.default.fileExists(atPath: theirs.path) && isWhole(place.url))
    }

    /// The Trash didn't work, and someone changed the old folder before the next start.
    @Test(arguments: [true, false]) func theOldFolderGoesLaterUnlessItChanged(isChanged: Bool) async throws {
        try await makeData()
        place.trashProblem.withLock { $0 = .fileWriteNoPermission }
        do { #expect(try await start(planning: .move(to: other)).folder.place?.path == other.path) }
        #expect(isWhole(place.url))
        place.trashProblem.withLock { $0 = nil }
        if isChanged { try write("later", to: place.file("Data/b.json")) }
        do { #expect(await place.choosing().open() != nil) }
        #expect(isWhole(other) && contents(of: place.url) == (isChanged ? ["Captures", "Data", "Large Files"] : ["Captures"]))
        #expect(contents(of: place.home).filter { $0 != "History" }.isEmpty)
    }

    // MARK: What the person chose

    @Test func theSameFolderIsNoChange() async throws {
        try await makeData()
        let folder = place.choosing()
        _ = try #require(await folder.open())
        for chosen in [place.url, place.file("Data"), place.url.deletingLastPathComponent()] { #expect(await folder.change(to: chosen) == .same) }
    }

    @Test func aFolderThatTugCanNotUseHasAReason() async throws {
        try await makeData()
        try write("theirs", to: place.home.appending(path: "x"))
        // The usual folder is Tug's own, also with something else in it. Here it is another one that has a `Data`.
        let folder = place.choosing()
        _ = try #require(await folder.open())
        for chosen in [place.home, place.file("Large Files")] {
            guard case .failed = await folder.change(to: chosen) else {
                Issue.record("\(chosen)")
                continue
            }
        }
    }

    @Test func otherDataIsUsedAndTheOldStays() async throws {
        try await makeData()
        try write(#"{"format":1,"id":"33333333-8B86-D011-B42D-00C04FC964FF"}"#, to: other.appending(path: "Data/tug.json"))
        try write("theirs", to: other.appending(path: "Data/actions.json"))
        do {
            let folder = place.choosing()
            _ = try #require(await folder.open())
            guard case .use(other, _) = await folder.change(to: other) else {
                Issue.record("No question")
                return
            }
        }
        let (folder, storage) = try await start(planning: .use(other))
        #expect(storage?.read("actions.json") == Data("theirs".utf8) && folder.stepProblem == nil && folder.place?.path == other.path)
        #expect(isWhole(place.url) && contents(of: place.bin).isEmpty)
    }

    /// Its disk was taken away between the click and the start.
    @Test func otherDataThatIsGoneChangesNothing() async throws {
        try await makeData()
        let (folder, storage) = try await start(planning: .use(other))
        #expect(storage?.read("Notes/a/note.json") != nil && folder.stepProblem != nil && !FileManager.default.fileExists(atPath: other.path))
    }

    /// Someone began to use the copy that a stopped move had left.
    @Test func dataThatCameToTheNewPlaceIsNotTakenForACopy() async throws {
        try await makeData()
        try write(#"{"format":1,"id":"\#(Self.id)"}"#, to: other.appending(path: "Data/tug.json"))
        try write("weeks of work", to: other.appending(path: "Data/actions.json"))
        let (folder, storage) = try await start(planning: .move(to: other))
        #expect(storage?.read("actions.json") == nil && folder.stepProblem != nil && isWhole(place.url))
    }

    @Test func withAFolderFromTheLaunchThereIsNoChange() async throws {
        let folder = place.folder()
        _ = try #require(await folder.open())
        #expect(await folder.change(to: other) == nil && !folder.canChange)
    }

    // MARK: The button

    private func pressChange(_ folder: DataFolder, chosen: URL?, isSure: Bool = true) async throws -> [DataSettings.Question] {
        let storage = try #require(await folder.open())
        var asked: [DataSettings.Question] = [], isDone = chosen == nil
        let view = DataSettings(
            folder: folder, older: OlderVersions(storage: storage), quit: { true }, ask: { asked.append($0); return isSure }, chooseFolder: { chosen },
            outsideTask: { step in step(); isDone = true }
        )
        #expect(press("Change…", in: draw(view, size: NSSize(width: 560, height: 900))))
        await until { isDone }
        return asked
    }

    @Test(arguments: [true, false]) func changeAsksAndThenQuits(isSure: Bool) async throws {
        try await makeData()
        let folder = place.choosing()
        #expect(try await pressChange(folder, chosen: other, isSure: isSure) == [.move(to: other)])
        #expect(folder.plan?.step == (isSure ? .move(to: other) : nil))
    }

    @Test func otherDataHasAQuestionOfItsOwn() async throws {
        try await makeData()
        try write(#"{"format":1,"id":"33333333-8B86-D011-B42D-00C04FC964FF"}"#, to: other.appending(path: "Data/tug.json"))
        let folder = place.choosing(), asked = try await pressChange(folder, chosen: other)
        #expect(asked.first?.title == "Use the data in this folder?" && asked.first?.text.contains("stays in") == true)
        #expect(folder.plan?.step == .use(other))
    }

    @Test(arguments: [true, false]) func noFolderAndTheSameFolderAskNothing(isCancelled: Bool) async throws {
        try await makeData()
        let folder = place.choosing()
        #expect(try await pressChange(folder, chosen: isCancelled ? nil : place.url).isEmpty && !folder.hasPlan)
    }

    // MARK: A lost disk

    @Test func aLostDiskCanBePutBackElsewhere() async throws {
        let test = try ChangeFolderTests(keepsHistory: true), place = test.place
        do {
            let storage = try #require(await place.choosing().use())
            storage.write(Data("1".utf8), to: "actions.json")
            _ = try await storage.versions()
        }
        let id = try #require(place.id)
        // As with a disk, the folder above it is gone too.
        try FileManager.default.removeItem(at: place.url.deletingLastPathComponent())
        do {
            let folder = place.choosing()
            #expect(await folder.open() == nil)
            #expect(await folder.use(test.other) == nil)
            #expect(folder.question == .startsEmpty(test.other, canPutBack: true))
            #expect(FolderScreen(of: folder)?.buttons == [.choose, .startEmpty(test.other), .putBackIn(test.other)])
            #expect(await folder.putBack(in: test.other)?.read("actions.json") == Data("1".utf8))
            #expect(folder.place?.path == test.other.path && folder.question == nil && folder.problem == nil)
        }
        #expect(try String(contentsOf: test.other.appending(path: "Data/tug.json"), encoding: .utf8).contains(id))
        #expect(await place.choosing().open()?.read("actions.json") != nil)
    }

    /// Two folders with one history would mix their versions.
    @Test func dataThatIsThereIsNotPutBackElsewhere() async throws {
        let test = try ChangeFolderTests(keepsHistory: true), place = test.place
        do {
            let storage = try #require(await place.choosing().use())
            storage.write(Data("1".utf8), to: "actions.json")
            #expect(await storage.finish() == nil)
        }
        try FileManager.default.removeItem(at: place.file("Data/tug.json"))
        let folder = place.choosing()
        #expect(await folder.open() == nil && folder.question == .incomplete(place.url))
        #expect(await folder.use(test.other) == nil)
        #expect(folder.question == .startsEmpty(test.other, canPutBack: false))
    }
}
