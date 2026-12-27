import Foundation
import Shared
import Testing
@testable import NotesFeature

/// What the preferences hold, and what a notification that waits in macOS holds. If this changes, people lose their reminders.
@Suite struct SavedNoteReminderTests {
    @Test func theFormatOfAReminderStays() throws {
        let subject = ReminderSubject(note: UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!, title: "Release checklist")
        let json = #"{"note":"6F9619FF-8B86-D011-B42D-00C04FC964FF","owner":"","repo":"","title":"Release checklist"}"#
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        #expect(String(decoding: try encoder.encode(subject), as: UTF8.self) == json)
        #expect(try JSONDecoder().decode(ReminderSubject.self, from: Data(json.utf8)) == subject)
    }
}
