import Foundation
import Testing
import TestSupport
@testable import StorageFeature

@MainActor @Suite(.oneAtATime) struct OldNotesTests {
    private let place = try! Place()
    private let a = "6F9619FF-8B86-D011-B42D-00C04FC964FF", b = "7F9619FF-8B86-D011-B42D-00C04FC964FF"

    @Test func theyMoveWithTheirFilesAndTheOldFolderGoesToTheTrash() async throws {
        try write("note a", to: place.file("Notes/\(a)/note.json"))
        try write("picture", to: place.file("Notes/\(a)/attachments/x.png"))
        // Tug can't read this one. It moves all the same.
        try write("{ not json", to: place.file("Notes/\(b)/note.json"))
        try write("no note", to: place.file("Notes/other.txt"))
        let left = "8F9619FF-8B86-D011-B42D-00C04FC964FF"
        try write("no note either", to: place.file("Notes/\(left)/attachments/x.png"))
        try makeFile(place.file("Notes/\(b)/attachments/video.mov"), bytes: 10_000_001)

        let storage = try await place.open()
        #expect(storage.names(in: "Notes") == [a, b] && storage.read("Notes/\(b)/note.json") == Data("{ not json".utf8))
        #expect(place.text("Data/Notes/\(a)/note.json") == "note a" && place.text("Data/Notes/\(a)/attachments/x.png") == "picture")
        #expect(storage.url(of: "Notes/\(b)/attachments/video.mov").deletingLastPathComponent().lastPathComponent == "Large Files")
        #expect(contents(of: place.url) == ["Data", "Large Files"] && contents(of: place.bin) == ["Notes"])
        #expect(contents(of: place.bin.appending(path: "Notes")) == [a, b, left, "other.txt"])
    }

    @Test func aMoveThatFailsGoesOnLater() async throws {
        for id in [a, b] {
            try write(id, to: place.file("Notes/\(id)/note.json"))
            try write(id, to: place.file("Notes/\(id)/attachments/x.png"))
        }
        // This one is copied before the other one fails.
        try makeFile(place.file("Notes/\(b)/attachments/a.mov"), bytes: 10_000_001)
        let locked = place.file("Notes/\(b)/attachments/x.png")
        try setRights(0, of: locked)
        let folder = place.folder()
        #expect(await folder.open() == nil)
        guard case .failed(let reason) = folder.problem else { return #expect(Bool(false)) }
        #expect(reason.contains("/Tug/Notes/\(b)/attachments/x.png") && reason.hasSuffix("“x.png”: Permission denied"))
        #expect(contents(of: place.file("Notes")) == [a, b] && contents(of: place.bin).isEmpty)
        #expect(place.text("Data/Notes/\(b)/note.json") == nil && contents(of: place.file("Large Files")).count == 1)

        try setRights(0o600, of: locked)
        let storage = try #require(await folder.open())
        #expect(storage.names(in: "Notes") == [a, b] && place.text("Data/Notes/\(b)/attachments/x.png") == b)
        #expect(storage.names(in: "Notes/\(b)/attachments") == ["a.mov", "x.png"] && contents(of: place.file("Large Files")).count == 1)
        // With the first copy of the large file. An older Tug could have replaced that file in between, so it is copied again.
        #expect(contents(of: place.bin).count == 2 && contents(of: place.bin).first == "Notes")
    }

    /// Someone started an older Tug later, or put the old folder back.
    @Test func laterOnlyNotesThatAreMissingMove() async throws {
        try write("old", to: place.file("Notes/\(a)/note.json"))
        try write("new", to: place.file("Data/Notes/\(a)/note.json"))
        try write("x", to: place.file("Data/Notes/\(a)/attachments/x.png"))
        // A later attachment doesn't bring the old text back.
        try write("y", to: place.file("Notes/\(a)/attachments/x.png"))
        try write("later", to: place.file("Notes/\(b.lowercased())/note.json"))
        let storage = try await place.open()
        #expect(storage.names(in: "Notes") == [a, b] && place.text("Data/Notes/\(a)/note.json") == "new")
        #expect(place.text("Data/Notes/\(a)/attachments/x.png") == "x")
        #expect(place.text("Data/Notes/\(b)/note.json") == "later" && contents(of: place.bin) == ["Notes"])
    }

    /// The move stopped, or someone put the old folder back, and then went on with an older Tug. An app can also change only an attachment.
    @Test(arguments: ["note.json", "attachments/x.png"]) func whatWasChangedInTheOldFolderSinceThenCounts(file: String) async throws {
        try write("Monday", to: place.file("Notes/\(a)/note.json"))
        try write("Monday", to: place.file("Notes/\(a)/attachments/x.png"))
        do { _ = try await place.open() }
        try FileManager.default.moveItem(at: place.bin.appending(path: "Notes"), to: place.file("Notes"))
        try write("Friday", to: place.file("Notes/\(a)/\(file)"))
        do { #expect(try await place.open().names(in: "Notes") == [a]) }
        #expect(place.text("Data/Notes/\(a)/\(file)") == "Friday")
        // What it had until then isn't lost either.
        #expect(contents(of: place.bin) == [a, "Notes"])
    }

    /// It would go on writing in the old folder.
    @Test func whileAnotherTugIsOpenNothingMoves() async throws {
        try write("note a", to: place.file("Notes/\(a)/note.json"))
        place.isOtherTugOpen = true
        let folder = place.folder()
        #expect(await folder.open() == nil)
        #expect(folder.problem == .inUse && contents(of: place.url) == ["Notes"])
        place.isOtherTugOpen = false
        do { #expect(await folder.open()?.names(in: "Notes") == [a]) }
        // Without old notes, the lock of the folder says enough.
        place.isOtherTugOpen = true
        #expect(await place.folder().open() != nil)
    }

    /// They have nothing to lose, and must not keep Tug closed for good.
    @Test func linksThatLeadToNoFileStayBehind() async throws {
        try write("note a", to: place.file("Notes/\(a)/note.json"))
        let folder = place.file("Notes/\(a)/attachments"), files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: folder.appending(path: "gone.png"), withDestinationURL: place.url.appending(path: "nowhere.png"))
        try files.createSymbolicLink(at: folder.appending(path: "folder"), withDestinationURL: place.bin)
        #expect(try await place.open().names(in: "Notes/\(a)") == ["note.json"])
        #expect(contents(of: place.bin) == ["Notes"])
    }

    /// As when someone moved it to a larger disk.
    @Test(arguments: ["", "/attachments"]) func aLinkToTheFolderOfANoteIsTheFolder(moved: String) async throws {
        try write("note a", to: place.file("Notes/\(a)/note.json"))
        try write("picture", to: place.file("Notes/\(a)/attachments/x.png"))
        let real = try temporaryFolder().appending(path: "real"), link = place.file("Notes/\(a)\(moved)")
        try FileManager.default.moveItem(at: link, to: real)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        try setRights(0, of: real)
        let folder = place.folder()
        #expect(await folder.open() == nil)
        #expect(folder.problem != nil && contents(of: place.bin).isEmpty)
        try setRights(0o700, of: real)
        #expect(await folder.open()?.names(in: "Notes/\(a)/attachments") == ["x.png"])
        #expect(place.text("Data/Notes/\(a)/attachments/x.png") == "picture")
        // Only the link is in the Trash.
        #expect(!contents(of: real).isEmpty && contents(of: place.bin) == ["Notes"])
    }

    /// Its disk isn't connected. The link would go to the Trash, and nobody would know what is missing.
    @Test(arguments: ["", "/attachments"]) func aLinkToAFolderThatIsNotThereKeepsTugClosed(moved: String) async throws {
        try write("note a", to: place.file("Notes/\(a)/note.json"))
        try write("picture", to: place.file("Notes/\(a)/attachments/x.png"))
        let away = try temporaryFolder().appending(path: "away"), disk = try temporaryFolder().appending(path: "disk")
        try FileManager.default.moveItem(at: place.file("Notes/\(a)\(moved)"), to: away)
        try FileManager.default.createSymbolicLink(at: place.file("Notes/\(a)\(moved)"), withDestinationURL: disk)
        let folder = place.folder()
        #expect(await folder.open() == nil)
        #expect(FolderScreen(of: folder)?.text.contains("/Notes/\(a)\(moved)\n") == true && contents(of: place.bin).isEmpty)
        try FileManager.default.moveItem(at: away, to: disk)
        #expect(await folder.open()?.names(in: "Notes/\(a)/attachments") == ["x.png"])
    }

    /// Otherwise its files would go to the Trash, and nobody would know.
    @Test(arguments: ["", "/attachments"], [0, 0o400]) func aFolderThatCanNotBeReadKeepsTugClosed(locked: String, rights: Int) async throws {
        try write("note a", to: place.file("Notes/\(a)/note.json"))
        try write("picture", to: place.file("Notes/\(a)/attachments/x.png"))
        try setRights(rights, of: place.file("Notes/\(a)\(locked)"))
        let folder = place.folder()
        #expect(await folder.open() == nil)
        #expect(folder.problem != nil && contents(of: place.bin).isEmpty)
        try setRights(0o700, of: place.file("Notes/\(a)\(locked)"))
        #expect(await folder.open()?.names(in: "Notes/\(a)/attachments") == ["x.png"])
    }

    @Test func withoutATrashTheOldFolderGetsAnotherName() async throws {
        try write("note a", to: place.file("Notes/\(a)/note.json"))
        place.trashProblem.withLock { $0 = .featureUnsupported }
        do { _ = try await place.open() }
        let left = contents(of: place.url)
        #expect(left.count == 2 && left[0] == "Data" && left[1].hasPrefix("Notes (moved "))
        #expect(contents(of: place.file(left[1])) == [a])
    }

    @Test func aLinkToTheOldFolderIsTheFolder() async throws {
        let real = try temporaryFolder()
        try write("note a", to: real.appending(path: "\(a)/note.json"))
        try FileManager.default.createDirectory(at: place.url, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: place.file("Notes"), withDestinationURL: real)
        #expect(try await place.open().names(in: "Notes") == [a])
        // Only the link is in the Trash.
        #expect(contents(of: real) == [a] && contents(of: place.url) == ["Data"])
    }
}
