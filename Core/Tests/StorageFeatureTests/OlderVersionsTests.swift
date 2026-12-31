import Foundation
import Shared
import SwiftUI
import Testing
import TestSupport
import VersionedFolder
@testable import StorageFeature

/// With the real git.
@MainActor @Suite struct OlderVersionsTests {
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

    @Test func theTabShowsTheFolderAndTheVersions() async throws {
        let folder = place.folder(), storage = try #require(await folder.open())
        let older = OlderVersions(storage: storage)
        await older.read()
        let window = draw(DataSettings(folder: folder, older: older), size: NSSize(width: 560, height: 700))
        #expect(window.contentView?.fittingSize.width ?? 0 > 0)
    }

    @Test(arguments: [true, false]) func goBackAsksAndThenQuits(isSure: Bool) async throws {
        let folder = place.folder(), storage = try #require(await folder.open()), older = OlderVersions(storage: storage)
        for text in ["1", "2"] {
            storage.write(Data(text.utf8), to: "actions.json")
            await older.read()
        }
        // The newest one is what is there now.
        older.selection = older.days[0].versions[0].id
        #expect(older.chosen == nil)
        let version = older.days[0].versions[1]
        older.selection = version.id
        var asked: [DataSettings.Question] = [], quits = 0
        let view = DataSettings(folder: folder, older: older, quit: { quits += 1 }, ask: { asked.append($0); return isSure })
        #expect(press("Go Back…", in: draw(view, size: NSSize(width: 560, height: 900))))
        #expect(asked == [.goBack(to: version.date)] && quits == (isSure ? 1 : 0))
        #expect(folder.plan?.step == (isSure ? .goBack(version: version.id) : nil))
    }
}
