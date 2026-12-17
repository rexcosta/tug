import Foundation
import GHWrapper

/// The account `gh` is logged in to, and the organizations it belongs to.
public struct Account: Equatable, Sendable {
    public var viewer: String
    public var organizations: [String]

    public init(viewer: String, organizations: [String]) {
        self.viewer = viewer
        self.organizations = organizations
    }
}

/// Reads GitHub, and posts comments, through the `gh` command line tool. The login stays
/// with `gh`: this never sees a token.
public struct GitHubClient: Sendable {
    /// How many repositories are read at once. GitHub limits clients that ask for too much together.
    private static let repositoriesAtOnce = 6

    private let cli: GitHubCLI

    public init(cli: GitHubCLI) {
        self.cli = cli
    }

    public init(runner: any CommandRunner, locateGH: @escaping @Sendable () -> String?) {
        self.init(cli: GitHubCLI(runner: runner, locateGH: locateGH))
    }

    /// The client of the app: the `gh` installed on this Mac.
    public static let live = GitHubClient(cli: GitHubCLI())

    // MARK: Setup

    /// Whether this Mac has `gh`. Looks at the disk only, so it can be asked at any time.
    public var isInstalled: Bool { cli.isInstalled }

    /// Logs `gh` in through the browser. `onCode` gets what the person must type on GitHub;
    /// the call returns once they did. `gh` keeps the token.
    public func logIn(onCode: @escaping @Sendable (LoginCode) -> Void) async throws {
        try await cli.logIn(onCode: onCode)
    }

    // MARK: Accounts

    public func account() async throws -> Account {
        let data: ViewerData = try await cli.graphql(Queries.viewer)
        return Account(viewer: data.viewer.login, organizations: data.viewer.organizations.nodes.compactMap { $0?.login })
    }

    /// GitHub's spelling of a user or organization, or nil if it has none with this name.
    public func canonicalLogin(of owner: String) async throws -> String? {
        let data: OwnerData = try await cli.graphql(Queries.owner, variables: ["owner": owner])
        return data.repositoryOwner?.login
    }

    // MARK: Repositories and PRs

    /// Every repository of `owner` with its open PRs. A repository that cannot be read keeps the
    /// PRs it has in `previous` and says why; a failure that concerns them all is thrown.
    public func snapshot(of owner: String, viewer: String, now: Date, previous: Snapshot?) async throws -> Snapshot {
        let summaries = try await cli.allPages { cursor in
            let data: RepositoriesData = try await cli.graphql(Queries.repositories, variables: ["owner": owner, "cursor": cursor])
            guard let found = data.repositoryOwner else {
                throw GitHubError.failed("GitHub has no account named \(owner)")
            }
            return found.repositories
        }
        let lastPRs = previous?.owner == owner ? previous?.repositories ?? [] : []

        let repositories = try await withThrowingTaskGroup(of: (Int, Repository).self) { group in
            var results = [Repository?](repeating: nil, count: summaries.count)
            var waiting = summaries.enumerated().makeIterator()

            func startNext() {
                guard let (index, summary) = waiting.next() else { return }
                group.addTask {
                    let last = lastPRs.first { $0.name == summary.name }?.prs ?? []
                    return (index, try await repository(summary, of: owner, lastPRs: last))
                }
            }

            for _ in 0..<Self.repositoriesAtOnce { startNext() }
            while let (index, repository) = try await group.next() {
                results[index] = repository
                startNext()
            }

            return results.compactMap { $0 }
        }

        return Snapshot(owner: owner, viewer: viewer, fetchedAt: now, repositories: repositories)
    }

    private func repository(_ summary: RepositoryNode, of owner: String, lastPRs: [PullRequest]) async throws -> Repository {
        var result = Repository(name: summary.name, url: summary.url, openPRCount: summary.pullRequests.totalCount, prs: [])

        guard result.openPRCount > 0 else { return result }

        do {
            result.prs = try await cli.allPages(limit: Repository.prLimit) { cursor in
                let data: PullRequestsData = try await cli.graphql(
                    Queries.pullRequests, variables: ["owner": owner, "name": summary.name, "cursor": cursor]
                )
                return data.repository.pullRequests
            }.map { $0.pullRequest(owner: owner, repo: summary.name) }
        } catch let error as GitHubError where !error.isSetupProblem {
            result.prs = lastPRs
            result.loadError = error.message
        }

        return result
    }

    // MARK: Comments

    public func comment(_ body: String, on pr: PullRequest) async throws {
        _ = try await cli.run(["pr", "comment", String(pr.number), "--repo", "\(pr.owner)/\(pr.repo)", "--body", body])
    }

    /// Every comment of the PR in full, oldest first: in its conversation, the reviews that have
    /// text, and the comments on its code.
    public func comments(of pr: PullRequest) async throws -> [PRComment] {
        let data: CommentsData = try await cli.graphql(
            Queries.comments, variables: ["owner": pr.owner, "name": pr.repo], numbers: ["number": pr.number]
        )
        let found = data.repository.pullRequest

        let conversation = found.comments.found.map { PRComment($0, kind: .conversation) }
        let reviews = found.reviews.found.compactMap { review -> PRComment? in
            guard let submittedAt = review.submittedAt, !review.body.isBlank else { return nil }
            return PRComment(
                kind: .review(Review.State(rawValue: review.state) ?? .pending), author: review.author?.actor ?? .ghost,
                body: review.body, createdAt: submittedAt, url: review.url
            )
        }
        let onCode = found.reviewThreads.found.flatMap { thread in
            let kind = PRComment.Kind.code(
                file: thread.path, line: thread.line ?? thread.originalLine, isResolved: thread.isResolved, isOutdated: thread.isOutdated
            )
            return thread.comments.found.map { PRComment($0, kind: kind) }
        }

        // The offset keeps comments of the same moment in the order above.
        return (conversation + reviews + onCode).enumerated()
            .sorted { ($0.element.createdAt, $0.offset) < ($1.element.createdAt, $1.offset) }
            .map(\.element)
    }
}
