import Foundation

private let idleInterval: TimeInterval = 48 * 60 * 60

/// GitHub logins ignore case.
func isSameLogin(_ a: String, _ b: String) -> Bool {
    a.caseInsensitiveCompare(b) == .orderedSame
}

extension Review {
    /// An approval, a change request, or a comment with text: not the empty review
    /// GitHub records for a reply on a line of code.
    var counts: Bool {
        switch state {
        case .approved, .changesRequested: true
        case .commented: !body.isBlank
        case .dismissed, .pending: false
        }
    }
}

// MARK: - People and activity

extension PullRequest {
    /// The newest of the opening, the last commit, the comments and the reviews. The opening
    /// counts because a commit can be days older than the PR that carries it.
    var lastChangeAt: Date {
        let reviewTimes = reviews.flatMap { [$0.submittedAt, $0.lastLineComment?.createdAt] }
        let times = [lastCommitAt] + comments.map(\.createdAt) + reviewTimes
        return times.compactMap { $0 }.reduce(createdAt, max)
    }

    func isIdle(at now: Date) -> Bool {
        now.timeIntervalSince(lastChangeAt) > idleInterval
    }

    /// A reviewer stays one after their review, when GitHub removes the request.
    /// A request to a team does not make its members reviewers.
    func role(of viewer: String) -> Role? {
        if isSameLogin(author.login, viewer) {
            return .author
        }

        let isRequested = reviewRequests.contains { request in
            if case .user(let actor) = request { isSameLogin(actor.login, viewer) } else { false }
        }
        let hasReviewed = reviews.contains { $0.counts && isSameLogin($0.author.login, viewer) }

        return isRequested || hasReviewed ? .reviewer : nil
    }

    /// Who a reminder mentions: the people and teams with a pending request or, with none
    /// pending, the people who reviewed. Never a bot, the author, or the viewer.
    func pingMentions(viewer: String) -> [String] {
        func mention(_ actor: Actor) -> String? {
            let isLeftOut = actor.isBot || actor == .ghost
                || isSameLogin(actor.login, author.login) || isSameLogin(actor.login, viewer)
            return isLeftOut ? nil : "@\(actor.login)"
        }

        let requested = reviewRequests.compactMap { request in
            switch request {
            case .user(let actor): mention(actor)
            case .team(let slug): "@\(owner)/\(slug)"
            }
        }
        let reviewed = reviews.filter(\.counts).compactMap { mention($0.author) }
        var seen = Set<String>()

        return (requested.isEmpty ? reviewed : requested).filter { seen.insert($0).inserted }
    }

    func canPing(viewer: String, at now: Date) -> Bool {
        role(of: viewer) != .author && isIdle(at: now) && !pingMentions(viewer: viewer).isEmpty
    }

    func pingText(viewer: String) -> String {
        "Just a quick reminder about this PR, \(pingMentions(viewer: viewer).joined(separator: " "))."
    }
}

// MARK: - Details

extension PullRequest {
    var reviewStatus: ReviewStatus {
        if isDraft {
            return .draft
        }

        return switch reviewDecision {
        case .approved: .approved
        case .changesRequested: .changesRequested
        case .reviewRequired, nil: .reviewRequired
        }
    }

    func checks(_ result: Check.Result) -> [Check] {
        checks.filter { $0.result == result }
    }

    /// Comments, line comments and reviews with text, from people only.
    var commentCount: Int {
        let humanReviews = reviews.filter { !$0.author.isBot }
        return comments.count { !$0.author.isBot }
            + humanReviews.reduce(0) { $0 + $1.lineCommentCount }
            + humanReviews.count { !$0.body.isBlank }
    }

    /// The newest comment, review or line comment that has text, from anyone.
    var lastMessage: Message? {
        let fromReviews = reviews.flatMap { review in
            [
                review.submittedAt.map { Message(author: review.author, body: review.body, createdAt: $0) },
                review.lastLineComment,
            ].compactMap { $0 }
        }
        return (comments + fromReviews).filter { !$0.body.isBlank }.max { $0.createdAt < $1.createdAt }
    }
}

// MARK: - Order

extension Repository {
    func isHighlighted(for viewer: String) -> Bool {
        prs.contains { $0.role(of: viewer) != nil }
    }

    /// The viewer's PRs apart from the rest; in each group drafts last, then newest first.
    func groupedPRs(viewer: String) -> (mine: [PullRequest], others: [PullRequest]) {
        let sorted = prs.sorted { a, b in
            a.isDraft == b.isDraft ? a.lastChangeAt > b.lastChangeAt : b.isDraft
        }
        return (sorted.filter { $0.role(of: viewer) != nil }, sorted.filter { $0.role(of: viewer) == nil })
    }
}

extension Snapshot {
    struct Sections: Equatable, Sendable {
        var pinned: [Repository]
        var others: [Repository]
        var withoutPRs: [Repository]
    }

    /// Only a pin moves a repository to `pinned`. Each section has the highlighted
    /// repositories first, then A to Z.
    func sections(pins: Set<String>) -> Sections {
        let sorted = repositories
            .map { (repository: $0, isHighlighted: $0.isHighlighted(for: viewer)) }
            .sorted { a, b in
                a.isHighlighted == b.isHighlighted
                    ? a.repository.name.caseInsensitiveCompare(b.repository.name) == .orderedAscending
                    : a.isHighlighted
            }
            .map(\.repository)
        let unpinned = sorted.filter { !pins.contains($0.name) }

        return Sections(
            pinned: sorted.filter { pins.contains($0.name) },
            others: unpinned.filter { $0.openPRCount > 0 },
            withoutPRs: unpinned.filter { $0.openPRCount == 0 }
        )
    }
}

extension [FoundPR] {
    var longestWaitingFirst: [FoundPR] { sorted { $0.waitingSince < $1.waitingSince } }

    /// What needs the person comes first, then what waits for others, and then the drafts. In each group, the newest PR comes first.
    var mostUrgentFirst: [FoundPR] { sorted { ($0.group, $1.pr.createdAt) < ($1.group, $0.pr.createdAt) } }
}

extension FoundPR {
    fileprivate var group: Int {
        switch status {
        case .conflicts, .checksFailed, .changesRequested, .readyToMerge: 0
        case .checksRunning, .reviewRequired, .approved, nil: 1
        case .draft: 2
        }
    }
}
