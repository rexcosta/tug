import Shared
import SwiftUI
import Testing
import TestSupport
@testable import StorageFeature

@MainActor @Suite struct DataFolderViewTests {
    private let place = try! Place()

    @Test func aProblemHasItsReasonAndAnotherTry() async throws {
        try write("{", to: place.file("Data/tug.json"))
        let folder = place.folder()
        var tries = 0
        #expect(await folder.open() == nil)
        let window = draw(DataFolderView(folder: folder) { tries += 1 } use: {})
        #expect(press("Try Again", in: window) && tries == 1)
        #expect(folder.problem?.text(of: place.url).hasPrefix("“tug.json” is damaged.\nTug keeps your data in ") == true)
    }

    /// Normally the folder is open before that.
    @Test func theProgressComesOnlyAfterAWhile() async throws {
        // In another view, as in the app. SwiftUI leaves out one that is empty there, with its task.
        let window = draw(VStack { DataFolderView(folder: place.folder()) {} use: {} })
        let isShown = {
            window.layoutIfNeeded()
            return !views(NSProgressIndicator.self, in: window.contentView).isEmpty
        }
        #expect(!isShown())
        await until { isShown() }
        #expect(isShown())
    }

    @Test func eachProblemHasItsWords() {
        let problems: [DataFolder.Problem] = [.inUse, .newer, .notFound, .noAccess, .failed("x")]
        #expect(problems.map(\.title) == [
            "Another Tug Is Open", "Your Data Needs a Newer Tug", "Tug Can’t Find Your Data", "Tug Can’t Use Your Folder", "Can’t Open Your Data",
        ])
        #expect(Set(problems.map { $0.text(of: place.url) }).count == 5)
    }

    @Test func theBarIsThereOnlyWhileSomethingCanNotBeSaved() async throws {
        let storage = try await place.open()
        let pressesTryAgain = { press("Try Again", in: draw(Text("content").folderProblems(of: storage))) }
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
        let pressesOK = { press("OK", in: draw(Text("content").folderProblems(of: storage))) }
        #expect(!pressesOK())
        storage.setAside("actions.json")
        #expect(pressesOK() && storage.unreadable.isEmpty && !pressesOK())
    }
}
