import Foundation
import Testing
import TestSupport
@testable import NotesFeature

@MainActor @Suite struct NoteExportTests {
    private let out = try! temporaryFolder()

    private func items(_ texts: [String]) -> [NoteExport.Item] {
        texts.map { NoteExport.Item(note: Note(text: $0, createdAt: at("2026-12-17T10:00:00Z")), files: []) }
    }

    /// The files in a zip file, sorted, without its folders (`zipinfo -1`).
    private func files(in zip: URL) throws -> [String] {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/zipinfo")
        process.arguments = ["-1", zip.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return text.split(separator: "\n").map(String.init).filter { !$0.hasSuffix("/") }.sorted()
    }

    @Test func eachNoteIsAFolderWithItsTextItsFileAndItsAttachments() async throws {
        var note = Note(text: "Release checklist\nShip it", createdAt: at("2026-12-17T10:00:00Z"))
        // A large file has another name where Tug keeps it.
        note.attachments = [NoteAttachment(fileName: "crash.png", size: 3, addedAt: note.createdAt)]
        let file = out.appending(path: "Large Files/crash 3F09A1.png")
        try write("png", to: file)
        let zip = out.appending(path: "notes.zip")
        try await NoteExport.export([.init(note: note, files: [file])] + items(["Bug: login/logout"]), to: zip)
        #expect(try files(in: zip) == [
            "Bug- login-logout/Bug- login-logout.txt", "Bug- login-logout/note.json",
            "Release checklist/Release checklist.txt", "Release checklist/attachments/crash.png", "Release checklist/note.json",
        ])
        let unpacked = out.appending(path: "unpacked")
        let ditto = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-x", "-k", zip.path, unpacked.path])
        ditto.waitUntilExit()
        #expect(try String(contentsOf: unpacked.appending(path: "Release checklist/Release checklist.txt"), encoding: .utf8) == "Release checklist\nShip it")
        #expect(try Note.decode(Data(contentsOf: unpacked.appending(path: "Release checklist/note.json"))) == note)
    }

    @Test func notesWithTheSameNameGetANumberWithCaseIgnored() async throws {
        let zip = out.appending(path: "notes.zip")
        try await NoteExport.export(items(["Plan", "plan"]), to: zip)
        #expect(try files(in: zip) == ["Plan/Plan.txt", "Plan/note.json", "plan 2/note.json", "plan 2/plan 2.txt"])
    }

    @Test func aLongTitleStillGivesAFolder() async throws {
        let zip = out.appending(path: "notes.zip")
        try await NoteExport.export(items([String(repeating: "a", count: 300)]), to: zip)
        let name = String(repeating: "a", count: 100)
        #expect(try files(in: zip) == ["\(name)/\(name).txt", "\(name)/note.json"])
    }

    @Test func aFailedExportLeavesTheOldFile() async throws {
        let zip = out.appending(path: "locked/notes.zip")
        try write("old", to: zip)
        try setRights(0o500, of: zip.deletingLastPathComponent())
        await #expect(throws: (any Error).self) { try await NoteExport.export(items(["x"]), to: zip) }
        #expect(try contents(of: zip.deletingLastPathComponent()) == ["notes.zip"] && String(contentsOf: zip, encoding: .utf8) == "old")
        try setRights(0o700, of: zip.deletingLastPathComponent())
    }

    /// Otherwise one would hold up all notes.
    @Test func anAttachmentThatIsGoneIsLeftOutAndNamed() async throws {
        var note = Note(text: "Plan", createdAt: at("2026-12-17T10:00:00Z"))
        note.attachments = ["gone.png", "x.png"].map { NoteAttachment(fileName: $0, size: 3, addedAt: note.createdAt) }
        try write("png", to: out.appending(path: "x.png"))
        let zip = out.appending(path: "notes.zip"), exporter = NoteExporter()
        await exporter.export([.init(note: note, files: note.attachments.map { out.appending(path: $0.fileName) })], to: zip)
        #expect(exporter.leftOut.keys.map(\.self) == [note.id] && exporter.leftOut[note.id]?.map(\.fileName) == ["gone.png"])
        #expect(try files(in: zip) == ["Plan/Plan.txt", "Plan/attachments/x.png", "Plan/note.json"] && exporter.failure == nil)
    }

    @Test func anExportReplacesAnOldFile() async throws {
        let zip = out.appending(path: "notes.zip")
        try write("old", to: zip)
        try await NoteExport.export(items(["one", "two"]), to: zip)
        #expect(try files(in: zip).count == 4)
    }

    @Test func theSuggestedNameIsTheTitleOrTheDate() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let note = Note(text: "Bug: login", createdAt: at("2026-12-17T10:00:00Z"))
        #expect(NoteExport.suggestedName(for: [note], on: at("2026-12-17T23:30:00Z"), calendar: utc) == "Bug- login.zip")
        #expect(NoteExport.suggestedName(for: [note, note], on: at("2026-12-17T23:30:00Z"), calendar: utc) == "Tug Notes 2026-12-17.zip")
    }
}
