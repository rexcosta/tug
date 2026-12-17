import Foundation
import Testing
@testable import DashboardCore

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

    @Test(arguments: [
        ("crash.png", [String](), "crash.png"), ("crash.png", ["crash.png"], "crash 2.png"),
        ("crash.png", ["crash.png", "crash 2.png"], "crash 3.png"), ("crash.png", ["Crash.png"], "crash 2.png"), ("README", ["README"], "README 2"),
    ])
    func aTakenNameGetsANumberWithCaseIgnored(name: String, taken: [String], expected: String) {
        #expect(uniqueFileName(name, taken: Set(taken)) == expected)
    }

    @Test(arguments: [("Bug: login/logout", "Bug- login-logout"), ("  .hidden title ", "hidden title"), ("", "New Note"), ("...", "New Note")])
    func aTitleBecomesASafeFileName(title: String, name: String) {
        #expect(fileSafeName(title) == name)
    }

    @Test func aLongTitleIsCutAt100Characters() {
        #expect(fileSafeName(String(repeating: "a", count: 300)) == String(repeating: "a", count: 100))
    }
}
