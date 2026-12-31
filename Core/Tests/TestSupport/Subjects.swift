import Foundation
import Shared

/// Subjects of each kind, as the features make them from their own types.
extension ReminderSubject {
    public static func pr(_ number: Int) -> Self {
        Self(
            owner: "your-org", repo: "app-ios", number: number, title: "PR \(number)",
            url: URL(string: "https://github.com/your-org/app-ios/pull/\(number)")
        )
    }

    public static let repository = Self(owner: "your-org", repo: "app-ios", url: URL(string: "https://github.com/your-org/app-ios"))
    public static let aNote = Self(note: UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!, title: "Release checklist")
    public static let newsItem = Self(
        news: News(feed: URL(string: "https://example.com/feed")!, item: "7", source: "Example"), title: "Item 7",
        url: URL(string: "https://example.com/7")!
    )
    /// One that is only in Tug. Without a time, it is on 14 January 2027, from 16:00 to 16:30 in Lisbon.
    public static func event(_ time: EventTime = moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z"), title: String = "Dentist") -> Self {
        Self(event: Event(own: UUID(uuidString: "33333333-8B86-D011-B42D-00C04FC964FF")!, time: time), title: title)
    }
    /// One of the Calendar app, at the same time.
    public static func macEvent(
        _ time: EventTime = moments("2027-01-14T16:00:00Z", "2027-01-14T16:30:00Z"), id: String = "A", title: String = "Dentist"
    ) -> Self {
        let work = Event.Mac.Home(id: "work", name: "Work", account: "iCloud"), planned = EventStart.moment(at("2027-01-14T16:00:00Z"))
        return Self(
            event: Event(mac: .init(id: id, planned: planned, repeats: false, calendar: work, isOnlyOfDay: true, isOnlyOfWeek: true), time: time), title: title
        )
    }
    public static let workItem = Self(
        jira: Jira(site: "mysite.atlassian.net", key: "TEAM-431"), title: "Crash when saving a draft offline",
        url: URL(string: "https://mysite.atlassian.net/browse/TEAM-431")!
    )
}
