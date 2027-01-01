import Foundation
import os
import Shared
import Testing
import TestSupport
import VersionedFolder
@testable import StorageFeature

/// With the real git. Each `start()` is a new start of Tug.
@MainActor @Suite(.oneAtATime) struct GoBackTests {
    private let place = try! Place(keepsHistory: true)
    private static let note = "Notes/A/note.json"

    /// Saves what `change` does, and gives the ID of the version with it.
    @discardableResult
    private func run(_ change: (FolderStorage) async throws -> Void) async throws -> String {
        let storage = try await place.open()
        try await change(storage)
        #expect(await storage.finish() == nil)
        return try #require(try await storage.versions().first).id
    }

    private func start(planning step: NextStep) async throws -> (folder: DataFolder, storage: FolderStorage) {
        do {
            let folder = place.folder()
            _ = try #require(await folder.open())
            try folder.plan(step)
            #expect(folder.hasPlan)
        }
        return try await start()
    }

    private func start() async throws -> (folder: DataFolder, storage: FolderStorage) {
        let folder = place.folder()
        return (folder, try #require(await folder.open()))
    }

    private func write(_ text: String, _ path: String) -> (FolderStorage) -> Void { { $0.write(Data(text.utf8), to: path) } }

    @Test func theNextStartHasTheOlderData() async throws {
        let older = try await run(write("a", Self.note))
        try await run { $0.remove("Notes/A") }
        let (folder, storage) = try await start(planning: .goBack(version: older))
        #expect(storage.read(Self.note) == Data("a".utf8) && folder.stepProblem == nil && !folder.hasPlan)
        #expect(!contents(of: place.url).contains("next.json"))
    }

    /// The older version has the old number, and this Tug writes into what comes back.
    @Test func goingBackKeepsTheNewNumber() async throws {
        let older = try await run(write("1", "actions.json"))
        let mark = try #require(place.text("Data/tug.json"))
        let before: String
        do {
            let storage = try await place.open()
            storage.write(Data(mark.replacingOccurrences(of: #""format" : 2"#, with: #""format" : 1"#).utf8), to: "tug.json")
            #expect(await storage.finish() == nil)
            before = try #require(try await storage.versions().first).id
        }
        #expect(try before != older && place.git("show", "\(before):tug.json").contains(#""format" : 1"#))
        let (folder, storage) = try await start(planning: .goBack(version: before))
        #expect(storage.read("actions.json") == Data("1".utf8) && folder.stepProblem == nil)
        #expect(place.text("Data/tug.json") == mark)
    }

    @Test func andForwardAgain() async throws {
        let older = try await run(write("1", "actions.json")), newer = try await run(write("2", "actions.json"))
        do { #expect(try await start(planning: .goBack(version: older)).storage.read("actions.json") == Data("1".utf8)) }
        #expect(try await start(planning: .goBack(version: newer)).storage.read("actions.json") == Data("2".utf8))
    }

    @Test func whatWasTypedLastIsInTheVersionBefore() async throws {
        let older = try await run(write("1", "actions.json"))
        do {
            let folder = place.folder(), storage = try #require(await folder.open())
            storage.write(Data("last".utf8), to: "actions.json")
            try folder.plan(.goBack(version: older))
            #expect(await storage.finish() == nil)
        }
        let storage = try await start().storage
        #expect(storage.read("actions.json") == Data("1".utf8))
        #expect(try place.git("show", "HEAD~1:actions.json") == "last")
    }

    @Test func aStepIsTriedOnlyOnce() async throws {
        let older = try await run(write("1", "actions.json"))
        try await run(write("2", "actions.json"))
        do {
            let folder = place.folder()
            _ = try #require(await folder.open())
            try folder.plan(.goBack(version: older))
        }
        try FileManager.default.moveItem(at: place.history, to: place.file("away"))
        try TestSupport.write("in the way", to: place.history)
        do {
            let (folder, storage) = try await start()
            #expect(storage.read("actions.json") == Data("2".utf8) && folder.stepProblem != nil)
        }
        try FileManager.default.removeItem(at: place.history)
        try FileManager.default.moveItem(at: place.file("away"), to: place.history)
        let (folder, storage) = try await start()
        #expect(storage.read("actions.json") == Data("2".utf8) && folder.stepProblem == nil)
    }

    /// Going back to one would make the next start ask whether the data is complete.
    @Test func aVersionWithoutAMarkIsNotUsed() async throws {
        try await run(write("1", "actions.json"))
        let id = try #require(place.id)
        let mark = try #require(place.text("Data/tug.json"))
        let without: String
        do {
            let storage = try await place.open()
            try FileManager.default.removeItem(at: place.file("Data/tug.json"))
            without = try #require(try await storage.versions().first).id
            try TestSupport.write(mark, to: place.file("Data/tug.json"))
            storage.write(Data("2".utf8), to: "actions.json")
            _ = try await storage.versions()
        }
        #expect(throws: (any Error).self) { try place.git("show", "\(without):tug.json") }
        let (folder, storage) = try await start(planning: .goBack(version: without))
        #expect(storage.read("actions.json") == Data("2".utf8) && folder.stepProblem != nil)
        #expect(place.id == id)
    }

    @Test func aVersionThatIsGoneChangesNothing() async throws {
        try await run(write("1", "actions.json"))
        let (folder, storage) = try await start(planning: .goBack(version: String(repeating: "0", count: 40)))
        #expect(storage.read("actions.json") == Data("1".utf8) && folder.stepProblem != nil)
    }

    /// As when Tug is stopped after some files have changed places.
    @Test func aStepThatWasCutOffEndsWithTheDataOfBefore() async throws {
        let older = try await run(write("1", "actions.json"))
        let before = try await run { storage in
            storage.write(Data("2".utf8), to: "actions.json")
            storage.write(Data("2".utf8), to: "reminders.json")
        }
        let id = try #require(place.id.flatMap(UUID.init))
        try Plan(step: .goBack(version: older), folder: id, before: before).save(in: place.url)
        try TestSupport.write("1", to: place.file("Data/actions.json"))
        do {
            let (folder, storage) = try await start()
            #expect(storage.read("actions.json") == Data("2".utf8) && storage.read("reminders.json") == Data("2".utf8))
            #expect(folder.stepProblem != nil && place.text("next.json") == nil)
        }
        #expect(try await start().folder.stepProblem == nil)
    }

    /// Without it, the next start couldn't notice that Tug was stopped in the middle.
    @Test func nothingChangesWhenTheVersionOfBeforeCanNotBeSaved() async throws {
        do {
            let folder = place.choosing(), storage = try #require(await folder.use())
            storage.write(Data("1".utf8), to: "actions.json")
            let older = try #require(try await storage.versions().first).id
            storage.write(Data("2".utf8), to: "actions.json")
            _ = try await storage.versions()
            try folder.plan(.goBack(version: older))
        }
        // The plan can be taken away, but nothing new can be written there.
        try chmod("+a", "everyone deny add_file", at: place.home)
        defer { try? chmod("-N", at: place.home) }
        let folder = place.choosing(), storage = try #require(await folder.open())
        #expect(storage.read("actions.json") == Data("2".utf8) && folder.stepProblem != nil)
        #expect(!contents(of: place.home).contains("next.json"))
    }

    private func chmod(_ arguments: String..., at item: URL) throws {
        let chmod = Process()
        chmod.executableURL = URL(filePath: "/bin/chmod")
        chmod.arguments = arguments + [item.path]
        try chmod.run()
        chmod.waitUntilExit()
        #expect(chmod.terminationStatus == 0)
    }

    @Test func whileAStepRunsThePlanSaysWhatWasThereBefore() async throws {
        let older = try await run(write("1", "actions.json")), before = try await run(write("2", "actions.json"))
        let id = try #require(place.id.flatMap(UUID.init)), folder = try await VersionedFolder.open(place.file("Data"), settings: settings(id))
        let saved = OSAllocatedUnfairLock<String?>(initialState: nil)
        try await folder.goBack(to: older, ofFolder: id) { version in saved.withLock { $0 = version } }
        #expect(saved.withLock(\.self) == before)
        await folder.close()
    }
    private func settings(_ id: UUID) -> VersionedFolder.Settings {
        .init(history: place.history.appending(path: "\(id.uuidString).git"), author: "Tug") { VersionTitle.text($0, $1) }
    }

    @Test func aCancelledQuitChangesNothing() async throws {
        let older = try await run(write("1", "actions.json"))
        try await run(write("2", "actions.json"))
        do {
            let folder = place.folder()
            _ = try #require(await folder.open())
            try folder.plan(.goBack(version: older))
            folder.forgetPlan()
            #expect(!folder.hasPlan)
        }
        #expect(try await start().storage.read("actions.json") == Data("2".utf8))
    }

    /// Such as when the person has chosen another folder in between.
    @Test func aPlanForAnotherFolderIsForgotten() async throws {
        let older = try await run(write("1", "actions.json"))
        try await run(write("2", "actions.json"))
        do {
            let folder = place.folder()
            _ = try #require(await folder.open())
            try folder.plan(.goBack(version: older))
        }
        let text = try #require(place.text("next.json")), id = try #require(place.id)
        try TestSupport.write(text.replacingOccurrences(of: id, with: UUID().uuidString), to: place.file("next.json"))
        let (folder, storage) = try await start()
        #expect(storage.read("actions.json") == Data("2".utf8) && folder.stepProblem == nil && place.text("next.json") == nil)
    }

    @Test func aLargeFileComesBackToo() async throws {
        let video = try temporaryFolder().appending(path: "a.mov"), path = "Notes/A/attachments/a.mov"
        try makeFile(video, bytes: 10_000_001)
        let older = try await run { _ = try await $0.copy(video, to: path) }
        try await run { $0.remove("Notes/A") }
        let storage = try await start(planning: .goBack(version: older)).storage
        #expect(try storage.url(of: path).resourceValues(forKeys: [.fileSizeKey]).fileSize == 10_000_001)
        #expect(contents(of: place.file("Large Files")).count == 1)
    }

    // MARK: Opening Tug again

    @Test func tugOpensAgainOnceTheOldOneHasEnded() async throws {
        let folder = try temporaryFolder(), log = folder.appending(path: "log"), opener = folder.appending(path: "open it")
        try TestSupport.write("#!/bin/sh\nprintf '%s\\n' \"$@\" > \"\(log.path)\"\n", to: opener)
        try setRights(0o755, of: opener)
        let old = Process()
        old.executableURL = URL(filePath: "/bin/sleep")
        old.arguments = ["30"]
        try old.run()
        let app = folder.appending(path: "Tug \"$HOME\".app")
        try Restart.open(app, arguments: ["-dataFolder", "/a b/$(c)"], after: old.processIdentifier, with: opener)
        try await Task.sleep(for: .milliseconds(500))
        #expect(!FileManager.default.fileExists(atPath: log.path))
        old.terminate()
        old.waitUntilExit()
        await until { (try? String(contentsOf: log, encoding: .utf8))?.hasSuffix("$(c)\n") == true }
        #expect(try String(contentsOf: log, encoding: .utf8) == "-n\n\(app.path)\n--args\n-dataFolder\n/a b/$(c)\n")
    }
}
