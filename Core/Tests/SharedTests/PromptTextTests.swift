import Foundation
import Testing
import TestSupport
@testable import Shared

@Suite struct PromptTextTests {
    private func comment(_ day: Int) -> PromptText.Comment { .init(who: "alice", at: at("2026-12-0\(day)T10:00:00Z"), body: "Comment \(day)") }

    @Test func eachCommentHasItsAuthorItsTimeAndWhatItIs() {
        let review = PromptText.Comment(who: "octocat", at: at("2026-12-03T09:00:00Z"), what: "review, approved", body: "Fine.")
        #expect(PromptText.comments([comment(2), review], timeZone: .gmt) == """
            alice, 2026-12-02 10:00, comment:
            Comment 2

            octocat, 2026-12-03 09:00, review, approved:
            Fine.
            """)
    }

    @Test func theTimeIsInTheGivenTimeZone() {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        #expect(PromptText.comments([comment(2)], timeZone: berlin).hasPrefix("alice, 2026-12-02 11:00, comment:"))
    }

    /// Each entry here is 43 characters, and 2 more go between two entries.
    @Test(arguments: [(100, "(2 older comments left out)"), (140, "(1 older comment left out)")])
    func theNewestCommentsThatFitAreKept(limit: Int, note: String) {
        let text = PromptText.comments((1...4).map(comment), timeZone: .gmt, limit: limit)
        #expect(text.hasPrefix(note + "\n\n"))
        #expect(text.hasSuffix("alice, 2026-12-04 10:00, comment:\nComment 4"))
        #expect(!text.contains("Comment 1"))
    }

    @Test func noCommentsIsNoText() { #expect(PromptText.comments([], timeZone: .gmt) == "") }
}
