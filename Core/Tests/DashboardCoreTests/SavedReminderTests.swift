import Foundation
import Testing
@testable import DashboardCore

private let noteID = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
private let item = NewsItem(id: .init(feed: feedURL, item: "7"), source: "Example", title: "Item 7", page: URL(string: "https://example.com/7")!, date: nil, text: "")

/// What the preferences hold, and what a notification that waits in macOS holds. If this changes, people lose their reminders.
@Suite struct SavedReminderTests {
    @Test(arguments: [
        (ReminderSubject(pr(1)), #"{"number":1,"owner":"your-org","repo":"app-ios","title":"PR 1","url":"https://github.com/your-org/app-ios/pull/1"}"#),
        (ReminderSubject(repo("app-ios"), owner: "your-org"), #"{"owner":"your-org","repo":"app-ios","url":"https://github.com/your-org/app-ios"}"#),
        (
            ReminderSubject(Note(id: noteID, text: "Release checklist", createdAt: at("2026-10-23T09:00:00Z"))),
            #"{"note":"6F9619FF-8B86-D011-B42D-00C04FC964FF","owner":"","repo":"","title":"Release checklist"}"#
        ),
        (
            ReminderSubject(item),
            #"{"news":{"feed":"https://example.com/feed","item":"7","source":"Example"},"owner":"","repo":"","title":"Item 7","url":"https://example.com/7"}"#
        ),
        (
            ReminderSubject(workItem()),
            #"{"jira":{"key":"TEAM-431","site":"mysite.atlassian.net"},"owner":"","repo":"","title":"Crash when saving a draft offline","url":"https://mysite.atlassian.net/browse/TEAM-431"}"#
        ),
    ])
    func theFormatOfASubjectStays(subject: ReminderSubject, json: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        #expect(String(decoding: try encoder.encode(subject), as: UTF8.self) == json)
        #expect(try JSONDecoder().decode(ReminderSubject.self, from: Data(json.utf8)) == subject)
    }
}
