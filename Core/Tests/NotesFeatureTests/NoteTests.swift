import Foundation
import Shared
import Testing
import TestSupport
@testable import NotesFeature

private let day = at("2026-12-17T10:00:00Z")

@Suite struct NoteTests {
    @Test(arguments: [
        ("Release checklist\nShip on Friday", "Release checklist"), ("\n   \n  Fix the login  \nmore", "Fix the login"),
        ("", "New Note"), (" \n\t\n", "New Note"),
    ])
    func theTitleIsTheFirstLineThatIsNotBlank(text: String, title: String) {
        #expect(Note(text: text, createdAt: day).title == title)
    }

    @Test func aNoteIsEmptyOnlyWithoutTextAndAttachments() {
        #expect(Note(text: " \n ", createdAt: day).isEmpty)
        #expect(!Note(text: "x", createdAt: day).isEmpty)
        #expect(!Note(createdAt: day, attachments: [NoteAttachment(fileName: "a.png", size: 1, addedAt: day)]).isEmpty)
    }

    @Test(arguments: [
        ("", true), ("login", true), ("LOGIN crash", true), ("  login   crash ", true), ("cafe", true), ("café", true), ("login deploy", false),
    ])
    func theSearchNeedsEveryWordAndIgnoresCaseAndAccents(search: String, matches: Bool) {
        #expect(Note(text: "The Login crash at the Café", createdAt: day).matches(search) == matches)
    }

    @Test func aNoteKeepsEverythingThroughItsFile() throws {
        let note = Note(
            text: "Hello", createdAt: day, changedAt: at("2026-12-17T11:00:00Z"),
            attachments: [NoteAttachment(fileName: "crash.png", size: 42, addedAt: at("2026-12-17T10:30:00Z"))]
        )
        #expect(try Note.decode(note.encoded()) == note)
        let json = try #require(String(data: note.encoded(), encoding: .utf8))
        #expect(json.contains(#""format" : 1"#))
        #expect(json.contains(#""createdAt" : "2026-12-17T10:00:00Z""#))
    }

    @Test func aFileOfANewerFormatIsNotRead() throws {
        let json = try #require(String(data: Note(createdAt: day).encoded(), encoding: .utf8))
        let newer = json.replacingOccurrences(of: #""format" : 1"#, with: #""format" : 2"#)
        #expect(throws: Note.NewerFormat(format: 2)) { try Note.decode(Data(newer.utf8)) }
    }

    @Test func aReminderAboutANoteHasItsIDAndItsTitle() {
        let note = Note(text: "Release checklist\nShip on Friday", createdAt: day)
        #expect(ReminderSubject(note) == ReminderSubject(note: note.id, title: "Release checklist"))
        #expect(ReminderSubject(note).id == ReminderSubject.id(ofNote: note.id))
    }
}
