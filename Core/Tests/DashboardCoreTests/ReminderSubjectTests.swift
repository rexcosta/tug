import Foundation
import Testing
@testable import DashboardCore

/// What News makes of its items for a reminder and for a note.
@Suite struct NewsReminderTests {
    private let item = NewsItem(id: .init(feed: feedURL, item: "7"), source: "Example", title: "Item 7", page: URL(string: "https://example.com/7")!, date: nil, text: "")

    @Test func aNewsItemHasAnIDThatNothingElseCanHave() {
        let subject = ReminderSubject(item)
        #expect(subject.id == "news:https://example.com/feed 7" && subject.id == ReminderSubject.id(ofNews: item.id))
        #expect(subject.name == "Item 7" && subject.url == item.page && subject.news?.id == item.id && subject.news?.source == "Example")
    }

    @Test func eachSubjectKnowsItsKind() {
        let note = UUID(), news = ReminderSubject(item)
        #expect(ReminderSubject(note: note, title: "a").kind == .note(note) && news.kind == .news(news.news!))
        #expect(ReminderSubject(pr(1)).kind == .pullRequest && ReminderSubject(repo("app-ios"), owner: "your-org").kind == .repository)
    }

    @Test func aNoteHasTheTitleAndTheLink() {
        #expect(item.noteText == "Item 7\nhttps://example.com/7")
    }
}

/// The same for the work items of Jira.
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
