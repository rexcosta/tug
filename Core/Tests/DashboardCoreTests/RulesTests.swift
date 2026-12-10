import Foundation
import Testing
@testable import DashboardCore

private let noon = at("2026-10-23T12:00:00Z")

@Suite struct RoleTests {
    @Test func theAuthorOfAPRIsItsAuthor() {
        #expect(pr(author: user(me)).role(of: me) == .author)
    }

    @Test func aReviewRequestMakesAReviewer() {
        #expect(pr(requests: [.user(user(me))]).role(of: me) == .reviewer)
    }

    @Test(arguments: [
        (Review.State.approved, "", Role?.some(.reviewer)),
        (.changesRequested, "", .reviewer),
        (.commented, "Looks good", .reviewer),
        (.commented, "  ", nil),
        (.dismissed, "old", nil),
    ])
    func aReviewerStaysOneAfterAReviewThatCounts(state: Review.State, body: String, role: Role?) {
        #expect(pr(reviews: [review(user(me), state, body: body)]).role(of: me) == role)
    }

    @Test func aTeamRequestDoesNotMakeAReviewer() {
        #expect(pr(requests: [.team(slug: "ios")]).role(of: me) == nil)
    }

    @Test func loginsMatchWithoutCase() {
        #expect(pr(author: user("OctoCat")).role(of: me) == .author)
    }
}

@Suite struct ActivityTests {
    @Test(arguments: [
        (pr(createdAt: "2026-10-21T12:00:00Z", lastCommitAt: "2026-10-20T09:00:00Z"), "2026-10-21T12:00:00Z"),
        (pr(lastCommitAt: "2026-10-21T12:00:00Z"), "2026-10-21T12:00:00Z"),
        (pr(comments: [message(user("bob"), "hi", "2026-10-22T12:00:00Z")]), "2026-10-22T12:00:00Z"),
        (pr(reviews: [review(at: "2026-10-22T13:00:00Z")]), "2026-10-22T13:00:00Z"),
        (pr(reviews: [review(lastLineComment: message(user("bob"), "nit", "2026-10-22T14:00:00Z"))]), "2026-10-22T14:00:00Z"),
    ])
    func theLastChangeIsTheNewestActivity(pr: PullRequest, expected: String) {
        #expect(pr.lastChangeAt == at(expected))
    }

    @Test func aPRIsIdleOnlyAfterMoreThan48Hours() {
        let quiet = pr(createdAt: "2026-10-21T12:00:00Z")
        #expect(!quiet.isIdle(at: noon))
        #expect(quiet.isIdle(at: noon.addingTimeInterval(1)))
    }

    @Test(arguments: [
        (30, "just now"), (12 * 60, "12 min ago"), (3 * 3600, "3 h ago"), (30 * 3600, "yesterday"), (3 * 86400, "3 days ago"),
    ] as [(Double, String)])
    func timesAreShort(seconds: Double, text: String) {
        #expect(ago(noon.addingTimeInterval(-seconds), now: noon) == text)
    }
}

@Suite struct PingTests {
    private let carol = ReviewRequest.user(user("carol"))

    @Test func pendingRequestsAreMentionedWithoutBotsTheAuthorOrMe() {
        let waiting = pr(
            author: user("frank"), reviews: [review(user("heidi"), .approved)],
            requests: [carol, .team(slug: "ios"), .user(bot("helper-bot")), .user(user(me))]
        )
        #expect(waiting.pingMentions(viewer: me) == ["@carol", "@your-org/ios"])
    }

    @Test func pastReviewersAreMentionedOnceWhenNobodyIsRequested() {
        let reviewed = pr(author: user("frank"), reviews: [
            review(user("heidi"), .approved), review(user("frank"), body: "reply"), review(bot("review-bot"), body: "summary"),
            review(user("erin")), review(.ghost, .approved), review(user("heidi"), body: "again"),
        ])
        #expect(reviewed.pingMentions(viewer: me) == ["@heidi"])
    }

    @Test func aPingNeedsAnotherAuthorAnIdlePRAndAReviewer() {
        let old = "2026-10-19T10:00:00Z"
        #expect(pr(author: user("frank"), createdAt: old, requests: [carol]).canPing(viewer: me, at: noon))
        #expect(!pr(author: user(me), createdAt: old, requests: [carol]).canPing(viewer: me, at: noon))
        #expect(!pr(author: user("frank"), createdAt: "2026-10-22T10:00:00Z", requests: [carol]).canPing(viewer: me, at: noon))
        #expect(!pr(author: user("frank"), createdAt: old, requests: [.user(bot("helper-bot"))]).canPing(viewer: me, at: noon))
    }

    @Test func theReminderNamesEveryReviewer() {
        let waiting = pr(author: user("frank"), requests: [carol, .user(user("heidi"))])
        #expect(waiting.pingText(viewer: me) == "Just a quick reminder about this PR, @carol @heidi.")
    }
}

@Suite struct DetailTests {
    @Test(arguments: [
        (true, ReviewDecision?.some(.approved), ReviewStatus.draft), (false, .approved, .approved),
        (false, .changesRequested, .changesRequested), (false, .reviewRequired, .reviewRequired), (false, nil, .reviewRequired),
    ])
    func draftWinsOverTheDecision(isDraft: Bool, decision: ReviewDecision?, status: ReviewStatus) {
        #expect(pr(isDraft: isDraft, decision: decision).reviewStatus == status)
    }

    @Test func checksSplitByResult() {
        let checked = pr(checks: [
            Check(name: "Build", result: .success), Check(name: "UI tests", result: .failure), Check(name: "Lint", result: .success),
        ])
        #expect(checked.checks(.success).map(\.name) == ["Build", "Lint"])
        #expect(checked.checks(.failure).map(\.name) == ["UI tests"])
        #expect(checked.checks(.pending).isEmpty)
    }

    @Test func theCommentCountLeavesOutBots() {
        let discussed = pr(
            comments: [message(user("alice")), message(user("bob")), message(bot("quality-bot"))],
            reviews: [
                review(user("alice"), body: "Two nits", lineComments: 3), review(bot("helper-bot"), body: "Summary", lineComments: 2),
                review(user("erin"), lineComments: 1),
            ]
        )
        #expect(discussed.commentCount == 7)
    }

    @Test func theLastMessageIsTheNewestTextAndMayBeFromABot() {
        let newest = message(bot("review-bot"), "newest", "2026-10-22T10:00:00Z")
        let discussed = pr(
            comments: [message(user("alice"), "old", "2026-10-21T10:00:00Z"), message(user("bob"), " ", "2026-10-23T10:00:00Z")],
            reviews: [review(bot("review-bot"), body: "newest", at: "2026-10-22T10:00:00Z")]
        )
        #expect(discussed.lastMessage == newest)
        #expect(pr().lastMessage == nil)
    }

    @Test func aLineCommentCanBeTheLastMessage() {
        let nit = message(user("bob"), "nit", "2026-10-22T10:00:00Z")
        #expect(pr(reviews: [review(body: "summary", lastLineComment: nit)]).lastMessage == nit)
    }

    @Test func longTextBecomesOneShortLine() {
        #expect(oneLine("a\n\n **b**   c") == "a **b** c")
        #expect(oneLine(String(repeating: "x", count: 130)) == String(repeating: "x", count: 119) + "…")
    }
}

@Suite struct OrderTests {
    private let snapshot = Snapshot(owner: "your-org", viewer: me, fetchedAt: noon, repositories: [
        repo("website"), repo("Android-widgets"), repo("admin-panel"), repo("zeta", [pr(author: user(me))]),
        repo("beta", [pr()]), repo("Alpha", [pr()]),
    ])

    @Test func highlightedRepositoriesComeFirstThenAToZWithoutCase() {
        let sections = snapshot.sections(pins: [])
        #expect(sections.pinned.isEmpty)
        #expect(sections.others.map(\.name) == ["zeta", "Alpha", "beta"])
        #expect(sections.withoutPRs.map(\.name) == ["admin-panel", "Android-widgets", "website"])
    }

    @Test func onlyPinsMoveARepositoryToPinnedAndUnknownPinsAreIgnored() {
        let sections = snapshot.sections(pins: ["website", "beta", "deleted-repo"])
        #expect(sections.pinned.map(\.name) == ["beta", "website"])
        #expect(sections.others.map(\.name) == ["zeta", "Alpha"])
        #expect(sections.withoutPRs.map(\.name) == ["admin-panel", "Android-widgets"])
    }

    @Test func myPRsAreApartWithDraftsLastAndNewestFirst() {
        let busy = repo("app", [
            pr(1, author: user(me), isDraft: true, createdAt: "2026-10-23T10:00:00Z"), pr(4, isDraft: true, createdAt: "2026-10-21T09:00:00Z"),
            pr(2, author: user(me), createdAt: "2026-10-20T10:00:00Z"), pr(5, createdAt: "2026-10-19T10:00:00Z"),
            pr(3, isDraft: true, createdAt: "2026-10-23T09:00:00Z"), pr(6, createdAt: "2026-10-22T10:00:00Z"),
        ])
        let groups = busy.groupedPRs(viewer: me)
        #expect(groups.mine.map(\.number) == [2, 1])
        #expect(groups.others.map(\.number) == [6, 5, 3, 4])
    }
}
