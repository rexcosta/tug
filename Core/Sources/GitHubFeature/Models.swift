import Foundation
import Shared

struct Actor: Hashable, Sendable {
    var login: String
    var isBot: Bool

    init(login: String, isBot: Bool = false) {
        self.login = login
        self.isBot = isBot
    }

    /// GitHub returns no author for a deleted account and shows it as "ghost".
    static let ghost = Actor(login: "ghost")
}

struct Message: Hashable, Sendable {
    var author: Actor
    var body: String
    var createdAt: Date

    init(author: Actor, body: String, createdAt: Date) {
        self.author = author
        self.body = body
        self.createdAt = createdAt
    }
}

struct Review: Hashable, Sendable {
    enum State: String, Sendable {
        case approved = "APPROVED"
        case changesRequested = "CHANGES_REQUESTED"
        case commented = "COMMENTED"
        case dismissed = "DISMISSED"
        case pending = "PENDING"
    }

    var author: Actor
    var state: State
    var body: String
    var submittedAt: Date?
    var lineCommentCount: Int
    var lastLineComment: Message?

    init(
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

enum ReviewRequest: Hashable, Sendable {
    case user(Actor)
    case team(slug: String)
}

struct Check: Hashable, Sendable {
    enum Result: Hashable, Sendable, CaseIterable {
        case failure, pending, success
    }

    var name: String
    var result: Result

    init(name: String, result: Result) {
        self.name = name
        self.result = result
    }
}

enum ReviewDecision: String, Sendable {
    case approved = "APPROVED"
    case changesRequested = "CHANGES_REQUESTED"
    case reviewRequired = "REVIEW_REQUIRED"
}

enum Role: Hashable, Sendable {
    case author, reviewer
}

enum ReviewStatus: Hashable, Sendable {
    case draft, approved, changesRequested, reviewRequired
}

struct PullRequest: Identifiable, Hashable, Sendable {
    var owner: String
    var repo: String
    var number: Int
    var title: String
    var url: URL
    var author: Actor
    var isDraft: Bool
    var reviewDecision: ReviewDecision?
    var createdAt: Date
    var lastCommitAt: Date?
    var comments: [Message]
    var reviews: [Review]
    var reviewRequests: [ReviewRequest]
    var checks: [Check]
    /// The PR's own branch, GitHub's head ref.
    var branch: String
    /// The branch the PR merges into.
    var baseBranch: String

    var id: String { "\(owner)/\(repo)#\(number)" }

    init(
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

struct Repository: Identifiable, Hashable, Sendable {
    /// The app reads this many PRs of a repository, the most recently updated ones. Some
    /// repositories have thousands, which would take longer than the time between refreshes.
    static let prLimit = 100

    var name: String
    var url: URL
    var openPRCount: Int
    var prs: [PullRequest]
    /// Why this repository's PRs could not be read; `prs` then holds the last ones that were.
    var loadError: String?

    var id: String { name }
    /// Whether the repository has more open PRs than the app reads.
    var hasUnreadPRs: Bool { prs.count >= Self.prLimit && openPRCount > prs.count }

    init(name: String, url: URL, openPRCount: Int, prs: [PullRequest], loadError: String? = nil) {
        self.name = name
        self.url = url
        self.openPRCount = openPRCount
        self.prs = prs
        self.loadError = loadError
    }
}

/// Everything one refresh read for one account.
struct Snapshot: Hashable, Sendable {
    var owner: String
    var viewer: String
    var fetchedAt: Date
    var repositories: [Repository]

    init(owner: String, viewer: String, fetchedAt: Date, repositories: [Repository]) {
        self.owner = owner
        self.viewer = viewer
        self.fetchedAt = fetchedAt
        self.repositories = repositories
    }
}

/// What the person has to do about a PR of their own, or what it waits for.
enum PRStatus: Hashable, Sendable {
    case draft, conflicts, checksFailed, changesRequested, readyToMerge, checksRunning, reviewRequired, approved
}

/// A PR that the search for the widgets found.
struct FoundPR: Identifiable, Hashable, Sendable {
    /// Without its comments, reviews and checks, which the search doesn't read.
    var pr: PullRequest
    /// Since when it waits for a review of the person.
    var waitingSince: Date
    /// Nil when GitHub says nothing about it.
    var status: PRStatus?

    var id: PullRequest.ID { pr.id }
}

/// What one search found in all of GitHub.
struct FoundPRs: Equatable, Sendable {
    var account: Account
    /// Those that wait for a review of the person, or of one of their teams.
    var waiting: [FoundPR]
    /// Those of the person.
    var mine: [FoundPR]
    var fetchedAt: Date
}

extension ReminderSubject {
    init(_ pr: PullRequest) { self.init(owner: pr.owner, repo: pr.repo, number: pr.number, title: pr.title, url: pr.url) }

    init(_ repository: Repository, owner: String) { self.init(owner: owner, repo: repository.name, url: repository.url) }
}
