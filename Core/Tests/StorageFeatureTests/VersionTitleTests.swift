import Foundation
import Testing
import VersionedFolder
@testable import StorageFeature

@Suite struct VersionTitleTests {
    private typealias Change = VersionedFolder.Change
    private static let note = "Notes/6F9619FF-8B86-D011-B42D-00C04FC964FF"

    private static func changes(_ kind: Change.Kind, _ paths: String...) -> [Change] { paths.map { Change(path: $0, kind: kind) } }

    @Test(arguments: [
        ("Notes, Reminders", changes(.changed, "\(note)/note.json", "reminders.json")),
        ("1 note deleted, Reminders", changes(.removed, "\(note)/note.json", "\(note)/attachments/a.png") + changes(.changed, "reminders.json")),
        ("2 notes deleted, Notes", changes(.removed, "Notes/1/note.json", "Notes/2/note.json") + changes(.added, "Notes/3/note.json")),
        ("Notes", changes(.removed, "\(note)/attachments/note.json")),
        ("Actions, Calendar, Firebase, GitHub, Jira, News", changes(
            .changed, "actions.json", "events.json", "firebase.json", "github.json", "jira.json", "news-read.json", "news.json"
        )),
        ("Calendar", changes(.changed, "calendar.json", "events.json")), ("Calendar", changes(.added, "calendar.json")),
        ("Other files", changes(.added, "actions (unreadable 2026-12-30 180203).json")),
        ("Actions, Settings", changes(.changed, "actions.json", "tug.json")),
    ]) private func aTitleSaysWhatChanged(title: String, changes: [Change]) {
        #expect(VersionTitle.text(.saved, changes) == title)
    }

    @Test func aTitleSaysWhyThereIsAVersion() throws {
        let changes = Self.changes(.changed, "actions.json"), utc = try #require(TimeZone(identifier: "UTC"))
        #expect(VersionTitle.text(.first, changes) == "The first version")
        #expect(VersionTitle.text(.found, changes) == "Found at the start or changed by someone else: Actions")
        #expect(VersionTitle.text(.wentBack(try Date("2026-12-30T18:02:03Z", strategy: .iso8601)), changes, timeZone: utc) == "Went back to 2026-12-30 18:02")
    }
}
