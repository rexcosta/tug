import Foundation
@testable import DashboardCore
/// The other test files here get it without an import of their own.
@_exported import TestSupport

let me = "octocat"

func user(_ login: String) -> Actor { Actor(login: login) }
func bot(_ login: String) -> Actor { Actor(login: login, isBot: true) }

func message(_ author: Actor = user("alice"), _ body: String = "hello", _ time: String = "2026-10-20T11:00:00Z") -> Message {
    Message(author: author, body: body, createdAt: at(time))
}

func review(
    _ author: Actor = user("erin"), _ state: Review.State = .commented, body: String = "",
    at time: String = "2026-10-20T11:00:00Z", lineComments: Int = 0, lastLineComment: Message? = nil
) -> Review {
    Review(author: author, state: state, body: body, submittedAt: at(time), lineCommentCount: lineComments, lastLineComment: lastLineComment)
}

func pr(
    _ number: Int = 1, repo: String = "app-ios", author: Actor = user("alice"), isDraft: Bool = false,
    decision: ReviewDecision? = .reviewRequired, createdAt: String = "2026-10-20T10:00:00Z", lastCommitAt: String? = nil,
    comments: [Message] = [], reviews: [Review] = [], requests: [ReviewRequest] = [], checks: [Check] = [],
    branch: String = "feature", baseBranch: String = "main"
) -> PullRequest {
    PullRequest(
        owner: "your-org", repo: repo, number: number, title: "PR \(number)",
        url: URL(string: "https://github.com/your-org/\(repo)/pull/\(number)")!, author: author, isDraft: isDraft,
        reviewDecision: decision, createdAt: at(createdAt), lastCommitAt: lastCommitAt.map(at), comments: comments,
        reviews: reviews, reviewRequests: requests, checks: checks, branch: branch, baseBranch: baseBranch
    )
}

func repo(_ name: String, _ prs: [PullRequest] = []) -> Repository {
    Repository(name: name, url: URL(string: "https://github.com/your-org/\(name)")!, openPRCount: prs.count, prs: prs)
}
