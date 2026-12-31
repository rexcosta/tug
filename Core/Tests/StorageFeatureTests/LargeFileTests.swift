import AppKit
import Shared
import Testing
import TestSupport
import VersionedFolder
@testable import StorageFeature

/// Where a large attachment goes. With the real git.
@MainActor @Suite struct LargeFileTests {
    private let place = try! Place(keepsHistory: true)
    private let path = "Notes/A/attachments/a.mov"

    private func file(_ bytes: UInt64, _ name: String = "a.mov") throws -> URL {
        let file = try temporaryFolder().appending(path: name)
        try makeFile(file, bytes: bytes)
        return file
    }

    private final class Asked { var questions: [LargeFileQuestion] = [] }
    private let asked = Asked()

    private func open(answer: LargeFileQuestion.Answer?) async throws -> FolderStorage {
        let storage = try await place.open()
        storage.askAboutLargeFiles = { [asked] question in
            asked.questions.append(question)
            return answer
        }
        return storage
    }

    @Test func onlyAFileOverTheLimitAsks() async throws {
        let storage = try await open(answer: .init(keepsVersions: true, isForAll: false))
        #expect(await storage.place(for: [try file(10_000_000), place.url]) == .bySize(over: 10_000_000) && asked.questions.isEmpty)
        #expect(await storage.place(for: [try file(10_000_001)]) == .versions)
        #expect(asked.questions == [LargeFileQuestion(files: [.init(name: "a.mov", size: 10_000_001)], over: 10_000_000)])
        // It wasn't for all.
        #expect(storage.largeFiles == .init())
    }

    /// The copy has what the link leads to.
    @Test func aLinkToALargeFileAsksToo() async throws {
        let storage = try await open(answer: nil), link = try temporaryFolder().appending(path: "link.mov")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: try file(10_000_001))
        #expect(await storage.place(for: [link]) == nil && asked.questions.first?.files.first?.name == "link.mov")
    }

    @Test func aChoiceOfALaterTugStaysWhenTheSizeChanges() async throws {
        do { _ = try await place.open() }
        let id = try #require(place.id)
        try write(#"{"format":1,"id":"\#(id)","largeFiles":"somewhere"}"#, to: place.file("Data/tug.json"))
        let storage = try await open(answer: nil)
        storage.largeFiles.over = 50_000_000
        #expect(await storage.finish() == nil)
        #expect(place.text("Data/tug.json")?.contains("somewhere") == true && place.text("Data/tug.json")?.contains("50000000") == true)
    }

    /// The Emulators window is in front when it makes a note.
    @Test func theQuestionIsInTheWindowWithTheNotes() {
        let windows = ["emulators", "notes"].map { name in
            let window = NSWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.identifier = NSUserInterfaceItemIdentifier(name)
            return window
        }
        #expect(LargeFileQuestion.window(named: "notes", in: windows) === windows[1])
        #expect(LargeFileQuestion.window(named: "notes", in: [windows[0]]) == nil)
    }

    @Test func severalFilesAskOnce() async throws {
        let storage = try await open(answer: .init(keepsVersions: false, isForAll: false))
        #expect(await storage.place(for: [try file(20_000_000), try file(5), try file(30_000_000, "b.mov")]) == .bySize(over: 10_000_000))
        #expect(asked.questions.count == 1 && asked.questions[0].title == "2 files are over \(fileSize(10_000_000))")
    }

    @Test func theWordsSayWhatEachPlaceCosts() {
        let question = LargeFileQuestion(files: [.init(name: "holiday.mov", size: 45_000_000)], over: 10_000_000)
        #expect(question.title == "“holiday.mov” has \(fileSize(45_000_000))")
        #expect(question.text.contains("In Large Files, it takes up its size once.") && question.text.contains("In git, Tug keeps its older versions too."))
    }

    @Test(arguments: [true, false]) func doNotAskAgainIsTheChoice(keepsVersions: Bool) async throws {
        do {
            let storage = try await open(answer: .init(keepsVersions: keepsVersions, isForAll: true))
            _ = await storage.place(for: [try file(10_000_001)])
            #expect(storage.largeFiles.choice == (keepsVersions ? .versions : .apart))
            #expect(await storage.finish() == nil)
        }
        #expect(place.text("Data/tug.json")?.contains(keepsVersions ? "versions" : "apart") == true)
        let storage = try await open(answer: nil)
        #expect(await storage.place(for: [try file(10_000_001)]) == (keepsVersions ? .versions : .bySize(over: 10_000_000)))
        #expect(asked.questions.count == 1)
    }

    @Test func cancelGivesNoPlace() async throws {
        let storage = try await open(answer: nil)
        #expect(await storage.place(for: [try file(10_000_001)]) == nil && storage.largeFiles == .init())
    }

    /// git is slow with them, and GitHub refuses them.
    @Test func over100MBNeverAsks() async throws {
        let storage = try await open(answer: nil), video = try file(100_000_001)
        #expect(await storage.place(for: [video]) == .bySize(over: 10_000_000) && asked.questions.isEmpty)
        _ = try await storage.copy(video, to: path, as: .versions)
        #expect(contents(of: place.file("Large Files")).count == 1)
    }

    @Test(arguments: [LargeFileRule.Choice.ask, .versions]) func withoutAHistoryLargeFilesStayApart(choice: LargeFileRule.Choice) async throws {
        try write("in the way", to: place.history)
        let storage = try await open(answer: nil)
        // Right after the start, when git hasn't been asked for anything yet.
        storage.largeFiles.choice = choice
        #expect(await storage.place(for: [try file(10_000_001)]) == .bySize(over: 10_000_000) && asked.questions.isEmpty)
    }

    @Test func aFileInTheVersionsComesBackAsItWas() async throws {
        let older: String
        do {
            let storage = try await open(answer: nil), video = try file(10_000_001)
            _ = try await storage.copy(video, to: path, as: .versions)
            #expect(contents(of: place.file("Large Files")).isEmpty && storage.url(of: path).path == place.file("Data/\(path)").path)
            older = try #require(try await storage.versions().first).id
            try write("changed", to: place.file("Data/\(path)"))
            _ = try await storage.versions()
        }
        do {
            let folder = place.folder()
            _ = try #require(await folder.open())
            try folder.plan(.goBack(version: older))
        }
        let storage = try await place.open()
        #expect(try storage.url(of: path).resourceValues(forKeys: [.fileSizeKey]).fileSize == 10_000_001)
    }

    /// One that was in the versions doesn't go to Large Files when its note comes back, and the other way round.
    @Test(arguments: [true, false]) func aNoteThatComesBackKeepsItsPlaces(keepsVersions: Bool) async throws {
        let id = UUID(), path = "Notes/\(id.uuidString)/attachments/a.mov", storage = try await open(answer: nil)
        _ = try await storage.copy(try file(3_000_000), to: path, as: keepsVersions ? .versions : .bySize(over: 1_000_000))
        storage.write(Data("note".utf8), to: "Notes/\(id.uuidString)/note.json")
        _ = try await storage.versions()
        storage.remove("Notes/\(id.uuidString)")
        storage.largeFiles.over = keepsVersions ? 1_000_000 : 50_000_000
        let found = try await storage.deletedNotes(in: try #require(try await storage.versions().first).id)
        #expect(try await storage.bringBack(found.notes).isEmpty)
        #expect(storage.url(of: path).path.contains("/Large Files/") == !keepsVersions)
    }

    @Test func theLimitIsSavedAndUsed() async throws {
        do {
            let storage = try await open(answer: nil)
            storage.largeFiles = .init(over: 50_000_000, choice: .ask)
            #expect(await storage.finish() == nil)
        }
        let storage = try await open(answer: nil)
        #expect(storage.largeFiles.over == 50_000_000)
        #expect(await storage.place(for: [try file(45_000_000)]) == .bySize(over: 50_000_000) && asked.questions.isEmpty)
    }

    /// The format stays 1: a Tug from before the choice opens the folder, and so does this one with what a later Tug might write.
    @Test func otherTugsReadTheMark() async throws {
        struct Before: Decodable { let format: Int, id: UUID }
        let storage = try await open(answer: nil), id = try #require(place.id)
        storage.largeFiles = .init(over: 1_000_000, choice: .versions)
        #expect(await storage.finish() == nil)
        let mark = try JSONDecoder().decode(Before.self, from: Data(contentsOf: place.file("Data/tug.json")))
        #expect(mark.format == 1 && mark.id.uuidString == id)
        let later = Data(#"{"format":1,"id":"\#(id)","largeFiles":"somewhere","largeOver":-5}"#.utf8)
        #expect(LargeFileRule(in: later) == .init())
        try later.write(to: place.file("Data/tug.json"))
        #expect(try Marker.id(in: place.file("Data"))?.uuidString == id)
    }
}
