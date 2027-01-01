import AppKit
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import StorageFeature

@MainActor @Suite(.oneAtATime) struct DataFolderViewTests {
    private let place = try! Place()

    /// The screen of a folder, with a folder panel that gives `chosen`. What the buttons do happens at once.
    private func window(_ folder: DataFolder, chosen: URL? = nil) -> NSWindow {
        draw(DataFolderView(folder: folder, chooseFolder: { chosen }) { step in Task { self.opened.storage = await step(folder) } })
    }
    private final class Opened { var storage: FolderStorage? }
    private let opened = Opened()

    @Test func aProblemHasItsReasonAndAnotherTry() async throws {
        try write("{", to: place.file("Data/tug.json"))
        let folder = place.folder()
        #expect(await folder.open() == nil)
        #expect(FolderScreen(of: folder)?.text.hasPrefix("“tug.json” is damaged.\nTug keeps your data in ") == true)
        try FileManager.default.removeItem(at: place.file("Data/tug.json"))
        #expect(press("Try Again", in: window(folder)))
        await until { opened.storage != nil }
        #expect(opened.storage != nil)
    }

    @Test func useThisFolderOpensTheUsualOne() async {
        let folder = place.choosing()
        #expect(await folder.open() == nil)
        #expect(press("Use This Folder", in: window(folder)))
        await until { opened.storage != nil }
        #expect(folder.place?.path == place.url.path && FolderScreen(of: folder) == nil)
    }

    @Test func anotherFolderIsLookedAtFirst() async throws {
        let folder = place.choosing(), other = place.bin.appending(path: "Other")
        #expect(await folder.open() == nil)
        // Cancel
        #expect(press("Choose Another Folder…", in: window(folder)) && folder.question == .place && !folder.isOpening)
        try write("x", to: other.appending(path: "Data/x.txt"))
        #expect(press("Choose Another Folder…", in: window(folder, chosen: other)))
        await until { opened.storage != nil }
        #expect(folder.place?.path == other.appending(path: "Tug").path && contents(of: other) == ["Data", "Tug"])
    }

    /// Two clicks in a row, or a click in two windows.
    @Test func aSecondClickMeanwhileDoesNothing() async throws {
        // It goes to the Trash while the folder opens.
        try write("x", to: place.home("Notes/x.txt"))
        let goOn = place.holdSteps(), folder = place.choosing()
        #expect(await folder.open() == nil)
        let first = Task { await folder.use() }
        await until { folder.isOpening }
        #expect(await folder.use() == nil)
        #expect(await folder.open() == nil)
        #expect(folder.isOpening && folder.problem == nil)
        goOn()
        #expect(await first.value != nil && folder.problem == nil)
    }

    /// After a first choice that didn't work, Tug tries the same folder again, and doesn't ask anew.
    @Test func anotherTryIsForTheSameFolder() async throws {
        let folder = place.choosing(), other = place.bin.appending(path: "Other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try setRights(0o500, of: other)
        #expect(await folder.use(other) == nil)
        #expect(folder.problem == .noAccess && FolderScreen(of: folder)?.text.contains(other.path) == true)
        try setRights(0o700, of: other)
        #expect(await folder.tryAgain() != nil && folder.place?.path == other.path)
    }

    private nonisolated static let folder = URL(filePath: "/Volumes/Stick/Tug")
    private nonisolated static let day = at("2026-12-24T10:00:00Z")

    @Test(arguments: [
        (nil, .place, "Where Tug Keeps Your Data", "in this folder", [.choose, .useUsual]),
        (nil, .hasData(folder, changed: day, oldStays: false), "This Folder Has Data of Tug", "It was last changed on", [.choose, .useData(folder)]),
        (nil, .hasData(folder, changed: day, oldStays: true), "This Folder Has Data of Tug", "until now stays in", [.choose, .useData(folder)]),
        (nil, .startsEmpty(folder, canPutBack: false), "Start Without Your Data?", "In /Volumes/Stick/Tug, it starts empty.", [.choose, .startEmpty(folder)]),
        (nil, .incomplete(folder), "Your Data May Not Be Complete", "tug.json", [.choose, .useAsItIs]),
        (nil, .taken(folder), "Tug Can’t Use This Folder", "/Volumes/Stick/Tug has a folder named", [.choose]),
        (.noAccess, nil, "Tug Can’t Use Your Folder", "macOS doesn’t let Tug use", [.openSettings, .choose, .tryAgain]),
        (.notFound, nil, "Tug Can’t Find Your Data", "isn’t connected", [.choose, .tryAgain]),
        (.inUse, nil, "Another Tug Is Open", "Quit the other one", [.tryAgain]),
        (.newer, nil, "Your Data Needs a Newer Tug", "leaves it as it is", [.choose]),
        (.failed("x"), nil, "Can’t Open Your Data", "x", [.choose, .tryAgain]),
    ] as [(DataFolder.Problem?, DataFolder.Question?, String, String, [FolderScreen.Button])])
    func eachStateHasItsWordsAndButtons(
        problem: DataFolder.Problem?, question: DataFolder.Question?, title: String, words: String, buttons: [FolderScreen.Button]
    ) throws {
        let screen = try #require(FolderScreen(problem, question, usual: Self.folder, home: place.home, at: Self.folder))
        #expect(screen.title == title && screen.text.contains(words) && screen.buttons == buttons, "\(screen)")
        // With `-dataFolder`, there is nothing to choose.
        #expect(FolderScreen(problem, nil, usual: nil, home: place.home, at: Self.folder)?.buttons.contains(.choose) != true)
    }

    /// Normally the folder is open before that.
    @Test func theProgressComesOnlyAfterAWhile() async throws {
        // In another view, as in the app. SwiftUI leaves out one that is empty there, with its task.
        let window = draw(VStack { DataFolderView(folder: place.folder()) { _ in } })
        let isShown = {
            window.layoutIfNeeded()
            return !views(NSProgressIndicator.self, in: window.contentView).isEmpty
        }
        #expect(!isShown())
        await until { isShown() }
        #expect(isShown())
    }

    @Test func theBarIsThereOnlyWhileSomethingCanNotBeSaved() async throws {
        let storage = try await place.open()
        let pressesTryAgain = { press("Try Again", in: draw(Text("content").folderProblems(of: storage, in: place.folder()))) }
        #expect(!pressesTryAgain())
        try setRights(0o500, of: place.file("Data"))
        storage.write(Data("1".utf8), to: "a.json")
        #expect(await storage.finish() != nil)
        try setRights(0o700, of: place.file("Data"))
        #expect(pressesTryAgain())
        await until { storage.problem == nil }
        #expect(!pressesTryAgain() && place.text("Data/a.json") == "1")
    }

    @Test func theBarOfAFileThatWasSetAsideStaysUntilThePersonHasSeenIt() async throws {
        try write("{ not json", to: place.file("Data/actions.json"))
        let storage = try await place.open()
        let pressesOK = { press("OK", in: draw(Text("content").folderProblems(of: storage, in: place.folder()))) }
        #expect(!pressesOK())
        storage.setAside("actions.json")
        #expect(pressesOK() && storage.unreadable.isEmpty && !pressesOK())
    }
}
