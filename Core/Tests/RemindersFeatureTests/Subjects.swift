import Foundation
import Shared

/// Subjects of each kind, as the features make them from their own types.
extension ReminderSubject {
    static func pr(_ number: Int) -> Self {
        Self(
            owner: "your-org", repo: "app-ios", number: number, title: "PR \(number)",
            url: URL(string: "https://github.com/your-org/app-ios/pull/\(number)")
        )
    }

    static let repository = Self(owner: "your-org", repo: "app-ios", url: URL(string: "https://github.com/your-org/app-ios"))
    static let aNote = Self(note: UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!, title: "Release checklist")
    static let newsItem = Self(
        news: News(feed: URL(string: "https://example.com/feed")!, item: "7", source: "Example"), title: "Item 7",
        url: URL(string: "https://example.com/7")!
    )
    static let workItem = Self(
        jira: Jira(site: "mysite.atlassian.net", key: "TEAM-431"), title: "Crash when saving a draft offline",
        url: URL(string: "https://mysite.atlassian.net/browse/TEAM-431")!
    )
}
