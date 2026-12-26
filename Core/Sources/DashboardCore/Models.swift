import Foundation

public struct Actor: Hashable, Sendable {
    public var login: String
    public var isBot: Bool

    public init(login: String, isBot: Bool = false) {
        self.login = login
        self.isBot = isBot
    }

    /// GitHub returns no author for a deleted account and shows it as "ghost".
    public static let ghost = Actor(login: "ghost")
}

public struct Message: Hashable, Sendable {
    public var author: Actor
    public var body: String
    public var createdAt: Date

    public init(author: Actor, body: String, createdAt: Date) {
        self.author = author
        self.body = body
        self.createdAt = createdAt
    }
}

public struct Review: Hashable, Sendable {
    public enum State: String, Sendable {
        case approved = "APPROVED"
        case changesRequested = "CHANGES_REQUESTED"
        case commented = "COMMENTED"
        case dismissed = "DISMISSED"
        case pending = "PENDING"
    }

    public var author: Actor
    public var state: State
    public var body: String
    public var submittedAt: Date?
    public var lineCommentCount: Int
    public var lastLineComment: Message?

    public init(
        author: Actor, state: State, body: String, submittedAt: Date?,
        lineCommentCount: Int = 0, lastLineComment: Message? = nil
    ) {
        self.author = author
        self.state = state
        self.body = body
        self.submittedAt = submittedAt
        self.lineCommentCount = lineCommentCount
        self.lastLineComment = lastLineComment
    }
}

public enum ReviewRequest: Hashable, Sendable {
    case user(Actor)
    case team(slug: String)
}

public struct Check: Hashable, Sendable {
    public enum Result: Hashable, Sendable, CaseIterable {
        case failure, pending, success
    }

    public var name: String
    public var result: Result

    public init(name: String, result: Result) {
        self.name = name
        self.result = result
    }
}

public enum ReviewDecision: String, Sendable {
    case approved = "APPROVED"
    case changesRequested = "CHANGES_REQUESTED"
    case reviewRequired = "REVIEW_REQUIRED"
}

public enum Role: Hashable, Sendable {
    case author, reviewer
}

public enum ReviewStatus: Hashable, Sendable {
    case draft, approved, changesRequested, reviewRequired
}

public struct PullRequest: Identifiable, Hashable, Sendable {
    public var owner: String
    public var repo: String
    public var number: Int
    public var title: String
    public var url: URL
    public var author: Actor
    public var isDraft: Bool
    public var reviewDecision: ReviewDecision?
    public var createdAt: Date
    public var lastCommitAt: Date?
    public var comments: [Message]
    public var reviews: [Review]
    public var reviewRequests: [ReviewRequest]
    public var checks: [Check]
    /// The PR's own branch, GitHub's head ref.
    public var branch: String
    /// The branch the PR merges into.
    public var baseBranch: String

    public var id: String { "\(owner)/\(repo)#\(number)" }

    public init(
        owner: String, repo: String, number: Int, title: String, url: URL, author: Actor, isDraft: Bool,
        reviewDecision: ReviewDecision?, createdAt: Date, lastCommitAt: Date?, comments: [Message],
        reviews: [Review], reviewRequests: [ReviewRequest], checks: [Check], branch: String = "", baseBranch: String = ""
    ) {
        self.owner = owner
        self.repo = repo
        self.number = number
        self.title = title
        self.url = url
        self.author = author
        self.isDraft = isDraft
        self.reviewDecision = reviewDecision
        self.createdAt = createdAt
        self.lastCommitAt = lastCommitAt
        self.comments = comments
        self.reviews = reviews
        self.reviewRequests = reviewRequests
        self.checks = checks
        self.branch = branch
        self.baseBranch = baseBranch
    }
}

public struct Repository: Identifiable, Hashable, Sendable {
    /// The app reads this many PRs of a repository, the most recently updated ones. Some
    /// public repositories have thousands, which would take longer than the time between refreshes.
    static let prLimit = 100

    public var name: String
    public var url: URL
    public var openPRCount: Int
    public var prs: [PullRequest]
    /// Why this repository's PRs could not be read; `prs` then holds the last ones that were.
    public var loadError: String?

    public var id: String { name }
    /// Whether the repository has more open PRs than the app reads.
    public var hasUnreadPRs: Bool { prs.count >= Self.prLimit && openPRCount > prs.count }

    public init(name: String, url: URL, openPRCount: Int, prs: [PullRequest], loadError: String? = nil) {
        self.name = name
        self.url = url
        self.openPRCount = openPRCount
        self.prs = prs
        self.loadError = loadError
    }
}

/// Everything one refresh read for one account.
public struct Snapshot: Hashable, Sendable {
    public var owner: String
    public var viewer: String
    public var fetchedAt: Date
    public var repositories: [Repository]

    public init(owner: String, viewer: String, fetchedAt: Date, repositories: [Repository]) {
        self.owner = owner
        self.viewer = viewer
        self.fetchedAt = fetchedAt
        self.repositories = repositories
    }
}

extension ReminderSubject {
    public init(_ pr: PullRequest) { self.init(owner: pr.owner, repo: pr.repo, number: pr.number, title: pr.title, url: pr.url) }

    public init(_ repository: Repository, owner: String) { self.init(owner: owner, repo: repository.name, url: repository.url) }
}
