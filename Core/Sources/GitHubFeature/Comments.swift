import Foundation
import GHWrapper
import Observation

/// A comment on a PR: in its conversation, the text of a review, or on a line of its code.
struct PRComment: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case conversation
        case review(Review.State)
        /// `line` is nil when GitHub knows no line, also not the one the comment was first made on.
        case code(file: String, line: Int?, isResolved: Bool, isOutdated: Bool)
    }

    var kind: Kind
    var author: Actor
    /// The whole text, not clipped.
    var body: String
    var createdAt: Date
    var url: URL

    var id: URL { url }

    init(kind: Kind, author: Actor, body: String, createdAt: Date, url: URL) {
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
    enum State: Equatable, Sendable { case loading, loaded([PRComment]), failed(String) }

    private struct Entry {
        var state: State
        /// The `lastChangeAt` of the PR the state is for.
        var version: Date
    }

    private var entries: [PullRequest.ID: Entry] = [:]
    /// The read of each PR that runs. The store owns it, so that a view whose task SwiftUI
    /// cancels cannot stop it halfway.
    private var running: [PullRequest.ID: Task<Void, Never>] = [:]

    @ObservationIgnored private let client: GitHubClient

    /// Reads GitHub through the `gh` of this Mac.
    public convenience init() { self.init(client: .live) }

    init(client: GitHubClient) {
        self.client = client
    }

    /// A PR that changed keeps the comments of its last version until the new ones arrive.
    func state(of pr: PullRequest) -> State {
        entries[pr.id]?.state ?? .loading
    }

    /// Reads the comments unless this version of the PR has them already. A read that runs is
    /// waited for first: it may be of an older version.
    func load(_ pr: PullRequest) async {
        if let read = running[pr.id] { await read.value }
        guard entries[pr.id]?.version != pr.lastChangeAt else { return }
        await read(pr)
    }

    /// Reads the comments again, as after a failure. A read that runs already is as fresh.
    func reload(_ pr: PullRequest) async {
        if let read = running[pr.id] {
            await read.value
        } else {
            await read(pr)
        }
    }

    /// Reads the comments now, for a prompt that must have the latest ones.
    func fresh(_ pr: PullRequest) async throws -> [PRComment] {
        let comments = try await client.comments(of: pr)
        entries[pr.id] = Entry(state: .loaded(comments), version: pr.lastChangeAt)
        return comments
    }

    private func read(_ pr: PullRequest) async {
        let read = Task {
            let state: State
            do {
                state = .loaded(try await client.comments(of: pr))
            } catch {
                state = .failed((error as? GitHubError)?.message ?? error.localizedDescription)
            }
            entries[pr.id] = Entry(state: state, version: pr.lastChangeAt)
        }
        running[pr.id] = read
        await read.value
        if running[pr.id] == read { running[pr.id] = nil }
    }
}
