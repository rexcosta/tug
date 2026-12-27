import Foundation
import Shared
import Testing
import TestSupport
@testable import GitHubFeature

func comment(
    _ kind: PRComment.Kind = .conversation, _ author: Actor = user("bob"), _ body: String = "Please rename it.",
    _ time: String = "2026-12-02T10:14:00Z", fragment: String = "issuecomment-1"
) -> PRComment {
    PRComment(kind: kind, author: author, body: body, createdAt: at(time), url: URL(string: "https://github.com/your-org/app-ios/pull/12#\(fragment)")!)
}

@MainActor @Suite struct PRActionTests {
    private let github = FakeGitHub(), pr12 = pr(12, repo: "app-ios", branch: "fix/login")
    private let repository: [Variable: String] = [.owner: "your-org", .repo: "app-ios", .repoURL: "https://github.com/your-org/app-ios"]
    private var ofPR: [Variable: String] {
        repository.merging([
            .branch: "fix/login", .baseBranch: "main", .prNumber: "12", .prTitle: "PR 12", .prURL: "https://github.com/your-org/app-ios/pull/12",
            .prAuthor: "alice",
        ]) { $1 }
    }

    private func branch() -> ActionTarget { .branch(pr12, comments: CommentsStore(client: github.client), timeZone: .gmt) }
    private func onComment(_ comment: PRComment) -> ActionTarget {
        .comment(comment, on: pr12, comments: CommentsStore(client: github.client), timeZone: .gmt)
    }

    @Test func aRepositoryHasItsValues() async throws {
        let url = URL(string: "https://github.com/your-org/app-ios")!
        let target = ActionTarget.repository(owner: "your-org", name: "app-ios", url: url)
        #expect(target.kind == .repository && target.folder == .repository(owner: "your-org", name: "app-ios", url: url))
        #expect(try await target.values([]) == repository)
    }

    @Test func aBranchHasTheValuesOfItsPRAndTheFolderOfItsRepository() async throws {
        #expect(branch().kind == .branch)
        #expect(branch().folder == .repository(owner: "your-org", name: "app-ios", url: URL(string: "https://github.com/your-org/app-ios")!))
        #expect(try await branch().values([]) == ofPR)
    }

    @Test func aCommentHasItsOwnValuesToo() async throws {
        let inConversation = onComment(comment())
        let own: [Variable: String] = [
            .commenter: "bob", .comment: "Please rename it.", .commentURL: "https://github.com/your-org/app-ios/pull/12#issuecomment-1",
        ]
        #expect(inConversation.kind == .comment && inConversation.folder == branch().folder)
        #expect(try await inConversation.values([]) == ofPR.merging(own) { $1 })
        let onCode = try await onComment(comment(.code(file: "Sources/App.swift", line: 42, isResolved: false, isOutdated: false))).values([])
        #expect(onCode[.file] == "Sources/App.swift" && onCode[.line] == "42")
    }

    @Test func theCommentsAreReadOnlyForAPromptThatHasThem() async throws {
        github.prComments = sampleComments
        for target in [branch(), onComment(comment())] {
            let before = github.calls.count
            #expect(try await target.values([.prTitle, .comment])[.comments] == nil && github.calls.count == before)
            let text = try #require(try await target.values([.comments])[.comments])
            #expect(github.calls.count == before + 1)
            #expect(text.hasPrefix("alice, 2026-12-01 09:00, on README.md line 7, outdated:\nTypo here\n\n"))
            #expect(text.contains("octocat, 2026-12-03 09:00, review, changes requested:\n"))
            #expect(text.contains("quality-bot (bot), 2026-12-03 11:00, on Sources/App.swift line 42, resolved:\n"))
        }
    }

    @Test func commentsThatCantBeReadSayWhy() async {
        github.commentsFail = true
        let error = await #expect(throws: ActionProblem.self) { try await branch().values([.comments]) }
        #expect(error?.localizedDescription.hasPrefix("Can’t read the comments of #12: ") == true)
        #expect(error?.localizedDescription.contains("502") == true)
    }

    @Test func aCommentOnAWholeFileHasNoLine() {
        let fixed = comment(.code(file: "README.md", line: nil, isResolved: true, isOutdated: true), bot("quality-bot"), "Fixed", "2026-12-03T11:00:00Z")
        #expect(PromptText.comments([.init(fixed)], timeZone: .gmt)
            == "quality-bot (bot), 2026-12-03 11:00, on README.md, resolved, outdated:\nFixed")
    }
}
