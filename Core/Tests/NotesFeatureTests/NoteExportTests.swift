import Foundation
import Testing
import TestSupport
@testable import NotesFeature

@MainActor @Suite struct NoteExportTests {
    private let folder = try! temporaryFolder()
    private let out = try! temporaryFolder()

    /// Notes with these texts, saved.
    private func notes(_ texts: [String], in store: NoteStore) throws -> [Note] {
        let ids = texts.map { text in
            let note = store.add()
            store.setText(text, of: note.id)
            return note.id
        }
        store.flush()
        return try ids.map { try #require(store.note($0)) }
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

    /// Every file under a folder, with its bytes.
    private func contents(of dir: URL) throws -> [String: Data] {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: dir.path)
        return paths.reduce(into: [:]) { result, path in
            let url = dir.appending(path: path)
            if !url.hasDirectoryPath, let data = try? Data(contentsOf: url) { result[path] = data }
        }
    }

    @Test func eachNoteIsAFolderWithItsTextItsFileAndItsAttachments() async throws {
        let store = NoteStore(folder: folder)
        let made = try notes(["Release checklist\nShip it", "Bug: login/logout"], in: store)
        try write("png", to: out.appending(path: "src/crash.png"))
        await store.addAttachments([out.appending(path: "src/crash.png")], to: made[0].id)
        let zip = out.appending(path: "notes.zip")
        try await NoteExport.export(made.map { store.note($0.id)! }, from: folder, to: zip)
        #expect(try files(in: zip) == [
            "Bug- login-logout/Bug- login-logout.txt", "Bug- login-logout/note.json",
            "Release checklist/Release checklist.txt", "Release checklist/attachments/crash.png", "Release checklist/note.json",
        ])
        let unpacked = out.appending(path: "unpacked")
        let ditto = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-x", "-k", zip.path, unpacked.path])
        ditto.waitUntilExit()
        #expect(try String(contentsOf: unpacked.appending(path: "Release checklist/Release checklist.txt"), encoding: .utf8) == "Release checklist\nShip it")
    }

    @Test func notesWithTheSameNameGetANumberWithCaseIgnored() async throws {
        let store = NoteStore(folder: folder)
        let zip = out.appending(path: "notes.zip")
        try await NoteExport.export(try notes(["Plan", "plan"], in: store), from: folder, to: zip)
        #expect(try files(in: zip) == ["Plan/Plan.txt", "Plan/note.json", "plan 2/note.json", "plan 2/plan 2.txt"])
    }

    @Test func aLongTitleStillGivesAFolder() async throws {
        let store = NoteStore(folder: folder)
        let zip = out.appending(path: "notes.zip")
        try await NoteExport.export(try notes([String(repeating: "a", count: 300)], in: store), from: folder, to: zip)
        let name = String(repeating: "a", count: 100)
        #expect(try files(in: zip) == ["\(name)/\(name).txt", "\(name)/note.json"])
    }

    @Test func aFailedExportLeavesNoFile() async throws {
        let store = NoteStore(folder: folder)
        let made = try notes(["x"], in: store)
        try FileManager.default.removeItem(at: NoteStore.noteFile(of: made[0].id, in: folder))
        let zip = out.appending(path: "notes.zip")
        await #expect(throws: (any Error).self) { try await NoteExport.export(made, from: folder, to: zip) }
        #expect(!FileManager.default.fileExists(atPath: zip.path))
    }

    @Test func anExportReplacesAnOldFileAndChangesNoNote() async throws {
        let store = NoteStore(folder: folder)
        let made = try notes(["one", "two"], in: store)
        let zip = out.appending(path: "notes.zip")
        try write("old", to: zip)
        let before = try contents(of: folder)
        try await NoteExport.export(made, from: folder, to: zip)
        #expect(try files(in: zip).count == 4)
        #expect(try contents(of: folder) == before)
    }

    @Test func theSuggestedNameIsTheTitleOrTheDate() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let note = Note(text: "Bug: login", createdAt: at("2026-12-17T10:00:00Z"))
        #expect(NoteExport.suggestedName(for: [note], on: at("2026-12-17T23:30:00Z"), calendar: utc) == "Bug- login.zip")
        #expect(NoteExport.suggestedName(for: [note, note], on: at("2026-12-17T23:30:00Z"), calendar: utc) == "Tug Notes 2026-12-17.zip")
    }
}
