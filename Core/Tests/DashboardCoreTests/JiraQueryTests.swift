import Foundation
import Testing
@testable import DashboardCore

@Suite struct JiraQueryTests {
    @Test func everyValueIsInQuotes() {
        #expect(JiraQuery.quoted(#"Ann "Bo" Lee\"#) == #""Ann \"Bo\" Lee\\""#)
        #expect(JiraQuery.work(of: "ann-1") == #"assignee = "ann-1" AND statusCategory != Done ORDER BY updated DESC"#)
        #expect(JiraQuery.others(in: ["TEAM", "OPS"])
            == #"project in ("OPS", "TEAM") AND statusCategory != Done AND assignee != currentUser() ORDER BY updated DESC"#)
        #expect(JiraQuery.items(whose: .reporter, is: " Ann\n Lee ") == #"reporter = "Ann Lee" ORDER BY updated DESC"#)
    }

    @Test func aNameCanNotAddToTheQuery() {
        #expect(JiraQuery.items(whose: .assignee, is: #"x" OR assignee != ""#) == #"assignee = "x\" OR assignee != \"" ORDER BY updated DESC"#)
    }

    @Test func whatIsKnownIsAskedForAShorterTime() {
        #expect(JiraQuery.changed(unknown: ["OPS-77"], known: ["TEAM-1", "TEAM-2"], minutes: 25)
            == #"(key in ("OPS-77") AND updated >= "-30d") OR (key in ("TEAM-1", "TEAM-2") AND updated >= "-25m") ORDER BY updated DESC"#)
        #expect(JiraQuery.changed(unknown: ["OPS-77"], known: [], minutes: 5) == #"(key in ("OPS-77") AND updated >= "-30d") ORDER BY updated DESC"#)
        // Never longer than 30 days: older comments don't show.
        #expect(JiraQuery.changed(unknown: [], known: ["TEAM-1"], minutes: 99_999) == #"(key in ("TEAM-1") AND updated >= "-43200m") ORDER BY updated DESC"#)
    }

    @Test(arguments: [
        ("mysite.atlassian.net", "mysite.atlassian.net"), (" https://MySite.atlassian.net/jira/your-work ", "mysite.atlassian.net"),
        ("mysite.atlassian.net:443/browse/TEAM-1", "mysite.atlassian.net"), ("mysite", "mysite.atlassian.net"), ("jira.example.com", "jira.example.com"),
        ("mysite.atlassian.net/", "mysite.atlassian.net"), ("", nil), ("  ", nil), ("my site", nil), ("--web", nil), ("sam@example.com", nil),
        ("https://", nil), ("https://sam:secret@mysite.atlassian.net", nil),
    ] as [(String, String?)])
    func aSiteCanBeWrittenInManyWays(text: String, host: String?) { #expect(JiraSite.host(in: text) == host) }
}
