import Foundation
import Shared
import SwiftUI
import Testing
import TestSupport
import VersionedFolder
@testable import StorageFeature

/// With the real git.
@MainActor @Suite(.oneAtATime) struct OlderVersionsTests {
    private let place = try! Place(keepsHistory: true)

    @Test func theFirstRowIsWhatIsThereNow() async throws {
        let storage = try await place.open(), older = OlderVersions(storage: storage)
        storage.write(Data("1".utf8), to: "actions.json")
        await older.read()
        storage.write(Data("2".utf8), to: "reminders.json")
        await older.read()
        #expect(older.days.flatMap(\.versions).map(\.title) == ["Reminders", "The first version"] && older.problem == nil)
        #expect(try place.git("show", "HEAD:reminders.json") == "2")
        #expect(older.olderVersionsSize > 0 && older.largeFilesSize == 0)
    }

    private func versions(_ times: [String]) -> [VersionedFolder.Version] { times.map { .init(id: $0, date: at($0), title: "Notes") } }

    @Test func versionsAreInDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let all = versions(["2026-12-31T01:00:00Z", "2026-12-30T23:00:00Z", "2026-12-30T08:00:00Z"])
        let days = OlderVersions.days(of: all, calendar: calendar)
        #expect(days.map(\.day) == [at("2026-12-31T00:00:00Z"), at("2026-12-30T00:00:00Z")])
        #expect(days.map { $0.versions.map(\.id) } == [[all[0].id], [all[1].id, all[2].id]])
    }

    @Test func aLongListComesInParts() async throws {
        let older = OlderVersions(storage: try await place.open())
        let start = at("2026-12-30T08:00:00Z")
        older.show((0..<101).map { .init(id: "\($0)", date: start.addingTimeInterval(Double(-$0)), title: "Notes") })
        #expect(older.days.flatMap(\.versions).count == 100 && older.hasMore)
        older.showMore()
        #expect(older.days.flatMap(\.versions).count == 101 && !older.hasMore)
    }

    @Test func withoutAHistoryTheListSaysWhy() async throws {
        try write("in the way", to: place.history)
        let older = OlderVersions(storage: try await place.open())
        await older.read()
        #expect(older.days.isEmpty && older.problem != nil)
        #expect(OlderVersions.words(for: .gitMissing).contains("xcode-select --install"))
    }

    @Test func theTabSaysWhatICloudDoes() {
        #expect(DataSettings.backup(isInICloud: true) == "iCloud Drive saves this folder, but not the older versions.")
        #expect(DataSettings.backup(isInICloud: false) == "iCloud doesn’t save this folder. Make sure that you have another backup.")
    }

    @Test(arguments: [true, false]) func goBackAsksAndThenQuits(isSure: Bool) async throws {
        let folder = place.folder(), storage = try #require(await folder.open()), older = OlderVersions(storage: storage)
        for text in ["1", "2"] {
            storage.write(Data(text.utf8), to: "actions.json")
            await older.read()
        }
        // The newest one is what is there now.
        let versions = older.days.flatMap(\.versions), version = versions[1]
        older.selection = versions[0].id
        #expect(older.chosen == nil)
        older.selection = version.id
        var asked: [DataSettings.Question] = [], quits = 0
        let view = DataSettings(folder: folder, older: older, quit: { quits += 1; return true }, ask: { asked.append($0); return isSure })
        #expect(press("Go Back…", in: draw(view, size: NSSize(width: 560, height: 900))))
        #expect(asked == [.goBack(to: version.date)] && quits == (isSure ? 1 : 0))
        #expect(folder.plan?.step == (isSure ? .goBack(version: version.id) : nil))
    }

    /// macOS refuses while another window has a sheet open. Then a later quit must not go back.
    @Test func aRefusedQuitForgetsThePlan() async throws {
        let folder = place.folder(), storage = try #require(await folder.open()), older = OlderVersions(storage: storage)
        for text in ["1", "2"] {
            storage.write(Data(text.utf8), to: "actions.json")
            await older.read()
        }
        older.selection = older.days.flatMap(\.versions)[1].id
        var wasPlanned = false
        let view = DataSettings(folder: folder, older: older, quit: { wasPlanned = folder.hasPlan; return false }, ask: { _ in true })
        #expect(press("Go Back…", in: draw(view, size: NSSize(width: 560, height: 900))))
        #expect(wasPlanned && !folder.hasPlan && place.text("next.json") == nil)
    }

    // MARK: Deleting them

    private func attach(_ name: String, to note: String, of storage: FolderStorage) async throws {
        let file = try temporaryFolder().appending(path: name)
        try makeFile(file, bytes: 10_000_001)
        _ = try await storage.copy(file, to: "Notes/\(note)/attachments/\(name)")
        storage.write(Data("password of \(note)".utf8), to: "Notes/\(note)/note.json")
    }

    @Test func onlyTheDataOfNowIsLeft() async throws {
        let storage = try await place.open(), older = OlderVersions(storage: storage)
        try await attach("gone.mov", to: "gone", of: storage)
        try await attach("stays.mov", to: "stays", of: storage)
        // Of the person, and not of Tug.
        try write("mine", to: place.file("Large Files/Invoice 202612.pdf"))
        await older.read()
        #expect(await storage.unusedLargeFilesSize() == 0)
        storage.remove("Notes/gone")
        await older.read()
        #expect(older.days.flatMap(\.versions).count >= 2)
        #expect(await storage.unusedLargeFilesSize() == 10_000_001)

        // Without waiting for it.
        storage.write(Data("last".utf8), to: "actions.json")
        try await older.deleteAll()
        #expect(older.days.flatMap(\.versions).count == 1)
        #expect(try place.git("show", "HEAD:actions.json") == "last")
        let objects = try place.git("cat-file", "--batch-all-objects", "--batch")
        #expect(objects.contains("password of stays") && !objects.contains("password of gone"))
        #expect(contents(of: place.bin).count == 1 && contents(of: place.bin)[0].hasPrefix("gone "))
        #expect(contents(of: place.file("Large Files")).count == 2 && FileManager.default.fileExists(atPath: place.file("Large Files/Invoice 202612.pdf").path))
        #expect(FileManager.default.fileExists(atPath: storage.url(of: "Notes/stays/attachments/stays.mov").path))

        // And it goes on.
        storage.write(Data("next".utf8), to: "actions.json")
        await older.read()
        #expect(older.days.flatMap(\.versions).count == 2 && older.problem == nil)
    }

    @Test func deletingWorksWithoutAHistory() async throws {
        try write("in the way", to: place.history)
        let storage = try await place.open(), older = OlderVersions(storage: storage)
        storage.write(Data("1".utf8), to: "actions.json")
        // What it can't do has a reason. The data is there in any case.
        try? await older.deleteAll()
        #expect(place.text("Data/actions.json") == "1" && older.days.isEmpty)
    }

    @Test(arguments: [true, false]) func deletingAsksFirst(isSure: Bool) async throws {
        let folder = place.folder(), storage = try #require(await folder.open()), older = OlderVersions(storage: storage)
        for text in ["1", "2"] {
            storage.write(Data(text.utf8), to: "actions.json")
            await older.read()
        }
        var asked: [DataSettings.Question] = []
        let view = DataSettings(folder: folder, older: older, ask: { asked.append($0); return isSure })
        #expect(press("Delete Older Versions…", in: draw(view, size: NSSize(width: 560, height: 900))))
        // Longer than it takes to delete them.
        if isSure { await until { older.days.flatMap(\.versions).count == 1 } } else { try await Task.sleep(for: .seconds(1)) }
        await older.read()
        #expect(asked == [.deleteOlderVersions(unused: 0)] && older.days.flatMap(\.versions).count == (isSure ? 1 : 2))
    }

    @Test func theQuestionSaysWhatGoesToTheTrash() {
        let start = "Large attachments that no note has anymore go to the Trash"
        #expect(DataSettings.Question.deleteOlderVersions(unused: 0).text.hasSuffix(start + "."))
        #expect(DataSettings.Question.deleteOlderVersions(unused: 45_000_000).text.hasSuffix(start + " (about \(fileSize(45_000_000)))."))
    }
}
