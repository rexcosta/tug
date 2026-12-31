import Foundation
import Testing
import TestSupport
@testable import StorageFeature

@Suite struct FolderChoiceTests {
    private let documents = try! temporaryFolder()
    private let home = try! temporaryFolder().appending(path: "Tug")
    private var usual: URL { documents.appending(path: "Tug") }
    private static let id = "6F9619FF-8B86-D011-B42D-00C04FC964FF"

    /// What Tug finds, with a path in Documents.
    private func look(at path: String) throws -> String {
        func name(_ url: URL) -> String { String(url.path.dropFirst(documents.path.count + 1)) }
        return switch try FolderChoice.look(at: documents.appending(path: path), usual: usual, home: home) {
        case .free(let url): "free: \(name(url))"
        case .hasData(let url, let id, _): "data \(id == UUID(uuidString: Self.id)): \(name(url))"
        case .taken(let url): "taken: \(name(url))"
        }
    }

    @Test(arguments: [
        // Itself
        ([], "New", "free: New"),
        (["New/.DS_Store"], "New", "free: New"),
        (["New/Data/tug.json", "New/x.txt"], "New", "data true: New"),
        (["New/Data/tug.json"], "New/Data", "data true: New"),
        // What a move left that stopped
        (["New/Data (moving)/tug.json"], "New", "free: New"),
        // The usual one, where captures can be
        (["Tug/iPhone.png"], "Tug", "free: Tug"),
        (["Tug/Data/x.txt"], "Tug", "taken: Tug"),
        (["Tug/Large Files/x.mov"], "Tug", "taken: Tug"),
        (["Tug/Data/.DS_Store"], "Tug", "free: Tug"),
        // Documents itself
        (["x.txt"], "", "free: Tug"),
        (["Tug/iPhone.png"], "", "free: Tug"),
        (["Tug/Data/tug.json"], "", "data true: Tug"),
        (["Tug/Data/x.txt"], "", "taken: Tug"),
        // One with files of the person
        (["Work/x.txt"], "Work", "free: Work/Tug"),
        (["Work/x.txt", "Work/Tug/Data/tug.json"], "Work", "data true: Work/Tug"),
        (["Work/tug/README.md"], "Work", "free: Work/Tug 2"),
        (["Work/Tug/x.txt", "Work/Tug 2/x.txt"], "Work", "free: Work/Tug 3"),
        (["Work/Tug"], "Work", "free: Work/Tug 2"),
        (["Work/Data/x.txt"], "Work", "free: Work/Tug"),
    ]) func whatTheFolderPanelGivesBecomes(files: [String], chosen: String, found: String) throws {
        for file in files {
            try write(file.hasSuffix("tug.json") ? #"{"format":1,"id":"\#(Self.id)"}"# : "x", to: documents.appending(path: file))
        }
        #expect(try look(at: chosen) == found)
    }

    @Test(arguments: ["", "Data", "History/x", "../tug/New"]) func tugsOwnFolderIsNoPlace(path: String) throws {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        #expect(throws: DataFolder.Problem.failed("Tug needs this folder for itself. Choose another one.")) {
            try FolderChoice.look(at: home.appending(path: path), usual: usual, home: home)
        }
    }

    @Test(arguments: ["Data/Notes", "Data/Notes/New", "Large Files"]) func aFolderInsideTugsDataIsNoPlace(path: String) throws {
        try write(#"{"format":1,"id":"\#(Self.id)"}"#, to: usual.appending(path: "Data/tug.json"))
        try write("x", to: usual.appending(path: "Data/Notes/1/note.json"))
        #expect(throws: DataFolder.Problem.self) { try FolderChoice.look(at: usual.appending(path: path), usual: usual, home: home) }
    }

    @Test func itSaysWhenTheDataWasLastChanged() throws {
        let data = usual.appending(path: "Data")
        try write(#"{"format":1,"id":"\#(Self.id)"}"#, to: data.appending(path: "tug.json"))
        try write("x", to: data.appending(path: "Notes/1/note.json"))
        for (path, time) in [("tug.json", "2026-12-01T10:00:00Z"), ("Notes/1/note.json", "2026-12-24T10:00:00Z")] {
            try FileManager.default.setAttributes([.modificationDate: at(time)], ofItemAtPath: data.appending(path: path).path)
        }
        let found = try FolderChoice.look(at: usual, usual: usual, home: home)
        #expect(found == .hasData(usual, id: UUID(uuidString: Self.id)!, changed: at("2026-12-24T10:00:00Z")))
    }
}
