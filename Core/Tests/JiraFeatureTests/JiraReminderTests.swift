import Foundation
import JiraWrapper
import Shared
import Testing
@testable import JiraFeature

/// What Jira makes of its work items for a reminder and for a note.
@Suite struct JiraReminderTests {
    private let item = workItem()

    @Test func aWorkItemHasAnIDThatNothingElseCanHave() {
        let subject = ReminderSubject(item)
        #expect(subject.id == "jira:mysite.atlassian.net/TEAM-431" && subject.id == ReminderSubject.id(ofJira: item) && subject.name == "TEAM-431")
        #expect(subject.title == "Crash when saving a draft offline" && subject.url?.absoluteString == "https://mysite.atlassian.net/browse/TEAM-431")
        #expect(subject.kind == .jira(.init(site: "mysite.atlassian.net", key: "TEAM-431")))
        #expect(ReminderSubject(workItem(site: "Other.atlassian.net")).id == "jira:other.atlassian.net/TEAM-431")
    }

    @Test func aNoteHasTheKeyTheTitleAndTheLink() {
        #expect(item.noteText == "TEAM-431 Crash when saving a draft offline\nhttps://mysite.atlassian.net/browse/TEAM-431")
    }
}
