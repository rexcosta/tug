import Foundation
import GHWrapper
import Observation

/// A comment on a PR: in its conversation, the text of a review, or on a line of its code.
public struct PRComment: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case conversation
        case review(Review.State)
        /// `line` is nil when GitHub knows no line, also not the one the comment was first made on.
        case code(file: String, line: Int?, isResolved: Bool, isOutdated: Bool)
    }

    public var kind: Kind
    public var author: Actor
    /// The whole text, not clipped.
    public var body: String
    public var createdAt: Date
    public var url: URL

    public var id: URL { url }

    public init(kind: Kind, author: Actor, body: String, createdAt: Date, url: URL) {
        self.kind = kind
        self.author = author
        self.body = body
        self.createdAt = createdAt
        self.url = url
    }

    init(_ node: CommentNode, kind: Kind) {
        self.init(kind: kind, author: node.author?.actor ?? .ghost, body: node.body, createdAt: node.createdAt, url: node.url)
    }
}

/// The comments of the PRs the person looks at, read once for each version of a PR.
@MainActor @Observable
public final class CommentsStore {
    public enum State: Equatable, Sendable { case loading, loaded([PRComment]), failed(String) }

    private struct Entry {
        var state: State
        /// The `lastChangeAt` of the PR the state is for.
        var version: Date
    }

    private var entries: [PullRequest.ID: Entry] = [:]
    private var reading: Set<PullRequest.ID> = []

    @ObservationIgnored private let client: GitHubClient

    public init(client: GitHubClient) {
        self.client = client
    }

    /// A PR that changed keeps the comments of its last version until the new ones arrive.
    public func state(of pr: PullRequest) -> State {
        entries[pr.id]?.state ?? .loading
    }

    /// Reads the comments unless this version of the PR has them already, or is being read.
    public func load(_ pr: PullRequest) async {
        guard entries[pr.id]?.version != pr.lastChangeAt, !reading.contains(pr.id) else { return }
        await read(pr)
    }

    /// Reads the comments again, as after a failure.
    public func reload(_ pr: PullRequest) async {
        await read(pr)
    }

    /// Reads the comments now, for a prompt that must have the latest ones.
    public func fresh(_ pr: PullRequest) async throws -> [PRComment] {
        let comments = try await client.comments(of: pr)
        entries[pr.id] = Entry(state: .loaded(comments), version: pr.lastChangeAt)
        return comments
    }

    private func read(_ pr: PullRequest) async {
        reading.insert(pr.id)
        defer { reading.remove(pr.id) }

        let state: State
        do {
            state = .loaded(try await client.comments(of: pr))
        } catch {
            state = .failed((error as? GitHubError)?.message ?? error.localizedDescription)
        }
        // A read that SwiftUI cancelled is not a failure: the next load must read again.
        guard !Task.isCancelled else { return }
        entries[pr.id] = Entry(state: state, version: pr.lastChangeAt)
    }
}
