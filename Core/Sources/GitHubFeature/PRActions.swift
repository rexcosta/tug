import Foundation
import GHWrapper
import Shared

extension ActionTarget {
    static func repository(owner: String, name: String, url: URL) -> ActionTarget {
        ActionTarget(kind: .repository, folder: .repository(owner: owner, name: name, url: url)) { _ in repositoryValues(owner, name, url) }
    }

    static func branch(_ pr: PullRequest, comments: CommentsStore, timeZone: TimeZone = .current) -> ActionTarget {
        ActionTarget(kind: .branch, folder: .repository(owner: pr.owner, name: pr.repo, url: pr.repositoryURL)) { used in
            try await values(of: pr, used, comments, timeZone)
        }
    }

    static func comment(
        _ comment: PRComment, on pr: PullRequest, comments: CommentsStore, timeZone: TimeZone = .current
    ) -> ActionTarget {
        ActionTarget(kind: .comment, folder: .repository(owner: pr.owner, name: pr.repo, url: pr.repositoryURL)) { used in
            var values = try await values(of: pr, used, comments, timeZone)
            values[.commenter] = comment.author.login
            values[.comment] = comment.body
            values[.commentURL] = comment.url.absoluteString
            if case .code(let file, let line, _, _) = comment.kind {
                values[.file] = file
                values[.line] = line.map(String.init) ?? ""
            }
            return values
        }
    }

    private static func repositoryValues(_ owner: String, _ name: String, _ url: URL) -> [Variable: String] {
        [.owner: owner, .repo: name, .repoURL: url.absoluteString]
    }

    @MainActor private static func values(
        of pr: PullRequest, _ used: Set<Variable>, _ comments: CommentsStore, _ timeZone: TimeZone
    ) async throws -> [Variable: String] {
        var values = repositoryValues(pr.owner, pr.repo, pr.repositoryURL)
        values[.branch] = pr.branch
        values[.baseBranch] = pr.baseBranch
        values[.prNumber] = String(pr.number)
        values[.prTitle] = pr.title
        values[.prURL] = pr.url.absoluteString
        values[.prAuthor] = pr.author.login
        guard used.contains(.comments) else { return values }
        do {
            // Read just before Terminal opens, so the prompt has the latest ones.
            values[.comments] = PromptText.comments(try await comments.fresh(pr).map(PromptText.Comment.init), timeZone: timeZone)
        } catch {
            throw ActionProblem("Can’t read the comments of #\(pr.number): \((error as? GitHubError)?.message ?? error.localizedDescription)")
        }
        return values
    }
}

extension PullRequest {
    /// The address of a PR is the one of its repository with `/pull/<number>` at the end.
    fileprivate var repositoryURL: URL {
        let address = url.deletingLastPathComponent().deletingLastPathComponent().absoluteString
        return URL(string: address.hasSuffix("/") ? String(address.dropLast()) : address) ?? url
    }
}

extension PromptText.Comment {
    init(_ comment: PRComment) {
        let what: String =
            switch comment.kind {
            case .conversation:
                "comment"
            case .review(let state):
                "review, \(state.word)"
            case .code(let file, let line, let isResolved, let isOutdated):
                (line.map { "on \(file) line \($0)" } ?? "on \(file)") + (isResolved ? ", resolved" : "") + (isOutdated ? ", outdated" : "")
            }
        self.init(who: comment.author.login + (comment.author.isBot ? " (bot)" : ""), at: comment.createdAt, what: what, body: comment.body)
    }
}

extension Review.State {
    fileprivate var word: String {
        switch self {
        case .approved: "approved"
        case .changesRequested: "changes requested"
        case .commented: "commented"
        case .dismissed: "dismissed"
        case .pending: "pending"
        }
    }
}
