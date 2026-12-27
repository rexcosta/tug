import Foundation
import GHWrapper

enum Queries {
    static let viewer = "query { viewer { login organizations(first: 100) { nodes { login } } } }"

    static let owner = "query($owner: String!) { repositoryOwner(login: $owner) { login } }"

    /// Archived repositories are left out: their PRs are read-only.
    static let repositories = """
        query($owner: String!, $cursor: String) { repositoryOwner(login: $owner) { \
        repositories(first: 100, after: $cursor, ownerAffiliations: [OWNER], isArchived: false, orderBy: {field: NAME, direction: ASC}) { \
        pageInfo { hasNextPage endCursor } nodes { name url pullRequests(states: OPEN) { totalCount } } } } }
        """

    static let pullRequests = """
        query($owner: String!, $name: String!, $cursor: String) { repository(owner: $owner, name: $name) { \
        pullRequests(states: OPEN, first: 25, after: $cursor, orderBy: {field: UPDATED_AT, direction: DESC}) { \
        pageInfo { hasNextPage endCursor } nodes { \
        number title url headRefName baseRefName isDraft createdAt reviewDecision author { __typename login } \
        comments(last: 100) { nodes { author { __typename login } body createdAt } } \
        reviews(last: 50) { nodes { author { __typename login } state body submittedAt \
        comments(last: 1) { totalCount nodes { author { __typename login } body createdAt } } } } \
        reviewRequests(first: 20) { nodes { requestedReviewer { __typename ... on User { login } ... on Bot { login } ... on Team { slug } } } } \
        commits(last: 1) { nodes { commit { committedDate statusCheckRollup { contexts(first: 100) { nodes { \
        __typename ... on CheckRun { name status conclusion } ... on StatusContext { context state } } } } } } } } } } }
        """

    /// The comments of one PR, in full: its conversation, the reviews, and the threads on its code.
    static let comments = """
        query($owner: String!, $name: String!, $number: Int!) { repository(owner: $owner, name: $name) { pullRequest(number: $number) { \
        comments(last: 100) { nodes { author { __typename login } body createdAt url } } \
        reviews(last: 50) { nodes { author { __typename login } state body submittedAt url } } \
        reviewThreads(last: 100) { nodes { isResolved isOutdated path line originalLine \
        comments(first: 50) { nodes { author { __typename login } body createdAt url } } } } } } }
        """
}

// The answers of the queries above, as far as the app reads them.

struct LoginNode: Decodable { var login: String }

struct ViewerData: Decodable {
    struct Viewer: Decodable {
        var login: String
        var organizations: Nodes<LoginNode>
    }

    var viewer: Viewer
}

struct OwnerData: Decodable { var repositoryOwner: LoginNode? }

struct RepositoriesData: Decodable {
    struct Owner: Decodable { var repositories: Page<RepositoryNode> }

    var repositoryOwner: Owner?
}

struct RepositoryNode: Decodable {
    struct Count: Decodable { var totalCount: Int }

    var name: String
    var url: URL
    var pullRequests: Count
}

struct PullRequestsData: Decodable {
    struct Repository: Decodable { var pullRequests: Page<PullRequestNode> }

    var repository: Repository
}

struct ActorNode: Decodable {
    var __typename: String
    var login: String?
    var slug: String?

    var actor: Actor? { login.map { Actor(login: $0, isBot: __typename == "Bot") } }
}

struct MessageNode: Decodable {
    var author: ActorNode?
    var body: String
    var createdAt: Date

    var message: Message { Message(author: author?.actor ?? .ghost, body: clip(body), createdAt: createdAt) }
}

struct ReviewNode: Decodable {
    struct Comments: Decodable {
        var totalCount: Int
        var nodes: [MessageNode?]
    }

    var author: ActorNode?
    var state: String
    var body: String
    var submittedAt: Date?
    var comments: Comments

    var review: Review {
        Review(
            author: author?.actor ?? .ghost, state: Review.State(rawValue: state) ?? .pending, body: clip(body),
            submittedAt: submittedAt, lineCommentCount: comments.totalCount,
            lastLineComment: comments.nodes.compactMap { $0 }.last?.message
        )
    }
}

struct CheckNode: Decodable {
    var __typename: String
    var name: String?
    var status: String?
    var conclusion: String?
    var context: String?
    var state: String?

    var check: Check? {
        switch __typename {
        case "CheckRun":
            let passed = ["SUCCESS", "NEUTRAL", "SKIPPED"].contains(conclusion ?? "")
            return Check(name: name ?? "", result: status != "COMPLETED" ? .pending : passed ? .success : .failure)
        case "StatusContext":
            let isPending = state == "PENDING" || state == "EXPECTED"
            return Check(name: context ?? "", result: state == "SUCCESS" ? .success : isPending ? .pending : .failure)
        default:
            return nil
        }
    }
}

struct PullRequestNode: Decodable {
    struct Request: Decodable {
        var requestedReviewer: ActorNode?

        var request: ReviewRequest? {
            switch requestedReviewer?.__typename {
            case "Team": requestedReviewer?.slug.map { .team(slug: $0) }
            case "User", "Bot": requestedReviewer?.actor.map { .user($0) }
            default: nil
            }
        }
    }

    struct CommitNode: Decodable {
        struct Commit: Decodable {
            struct Rollup: Decodable { var contexts: Nodes<CheckNode> }

            var committedDate: Date
            var statusCheckRollup: Rollup?
        }

        var commit: Commit
    }

    var number: Int
    var title: String
    var url: URL
    var headRefName: String
    var baseRefName: String
    var isDraft: Bool
    var createdAt: Date
    var reviewDecision: String?
    var author: ActorNode?
    var comments: Nodes<MessageNode>
    var reviews: Nodes<ReviewNode>
    var reviewRequests: Nodes<Request>
    var commits: Nodes<CommitNode>

    func pullRequest(owner: String, repo: String) -> PullRequest {
        let commit = commits.found.last?.commit

        return PullRequest(
            owner: owner, repo: repo, number: number, title: title, url: url, author: author?.actor ?? .ghost,
            isDraft: isDraft, reviewDecision: reviewDecision.flatMap(ReviewDecision.init), createdAt: createdAt,
            lastCommitAt: commit?.committedDate, comments: comments.found.map(\.message), reviews: reviews.found.map(\.review),
            reviewRequests: reviewRequests.found.compactMap(\.request),
            checks: commit?.statusCheckRollup?.contexts.found.compactMap(\.check) ?? [],
            branch: headRefName, baseBranch: baseRefName
        )
    }
}

struct CommentsData: Decodable {
    struct Repository: Decodable { var pullRequest: PullRequest }

    struct PullRequest: Decodable {
        var comments: Nodes<CommentNode>
        var reviews: Nodes<ReviewTextNode>
        var reviewThreads: Nodes<ThreadNode>
    }

    var repository: Repository
}

struct CommentNode: Decodable {
    var author: ActorNode?
    var body: String
    var createdAt: Date
    var url: URL
}

/// A review with its own text, not its comments on code.
struct ReviewTextNode: Decodable {
    var author: ActorNode?
    var state: String
    var body: String
    var submittedAt: Date?
    var url: URL
}

struct ThreadNode: Decodable {
    var isResolved: Bool
    var isOutdated: Bool
    var path: String
    var line: Int?
    var originalLine: Int?
    var comments: Nodes<CommentNode>
}

/// The app shows the start of a message only.
private func clip(_ body: String) -> String { String(body.prefix(1000)) }
