import Foundation
import Testing
@testable import DashboardCore

private let utc = TimeZone(identifier: "UTC")!
private let repository = ActionTarget.repository(owner: "your-org", name: "app-ios", url: URL(string: "https://github.com/your-org/app-ios")!)
private let pr12 = pr(12, repo: "app-ios", branch: "fix/login")

func comment(
    _ kind: PRComment.Kind = .conversation, _ author: Actor = user("bob"), _ body: String = "Please rename it.",
    _ time: String = "2026-12-02T10:14:00Z", fragment: String = "issuecomment-1"
) -> PRComment {
    PRComment(kind: kind, author: author, body: body, createdAt: at(time), url: URL(string: "https://github.com/your-org/app-ios/pull/12#\(fragment)")!)
}

@Suite struct VariableTests {
    @Test func eachKindOffersItsVariables() {
        #expect(Variable.available(for: .repository) == [.owner, .repo, .repoURL])
        #expect(Variable.available(for: .branch) == [.owner, .repo, .repoURL, .branch, .baseBranch, .prNumber, .prTitle, .prURL, .prAuthor, .comments])
        let news: [Variable] = [.newsTitle, .newsURL, .newsSource, .newsText]
        let jira: [Variable] = [.jiraKey, .jiraTitle, .jiraType, .jiraStatus, .jiraURL, .jiraDescription, .jiraComments]
        #expect(Variable.available(for: .news) == news && Variable.available(for: .jira) == jira)
        #expect(Variable.available(for: .comment) == Variable.allCases.filter { !news.contains($0) && !jira.contains($0) })
        #expect(Variable.repoURL.token == "{repo_url}")
        #expect(Variable.repo.summary == "The repository’s name, such as app-ios")
    }

    @Test func aRepositoryActionGetsTheRepositorysValues() {
        let values = Prompt.values(for: repository, comments: [])
        #expect(Prompt.fill("{owner}/{repo} at {repo_url}", kind: .repository, values: values) == "your-org/app-ios at https://github.com/your-org/app-ios")
    }

    @Test func aBranchActionGetsThePRsValues() {
        let values = Prompt.values(for: .branch(pr12), comments: [])
        let prompt = #"#{pr_number} "{pr_title}" by {pr_author}: {branch} into {base_branch}, {pr_url}, {repo_url}"#
        #expect(Prompt.fill(prompt, kind: .branch, values: values)
            == #"#12 "PR 12" by alice: fix/login into main, https://github.com/your-org/app-ios/pull/12, https://github.com/your-org/app-ios"#)
    }

    @Test func aCommentActionGetsTheCommentsValues() {
        let onCode = comment(.code(file: "Sources/App.swift", line: 42, isResolved: false, isOutdated: false), fragment: "discussion_r6")
        let values = Prompt.values(for: .comment(onCode, on: pr12), comments: [])
        #expect(Prompt.fill("{commenter}: {comment} ({file} {line}) {comment_url}", kind: .comment, values: values)
            == "bob: Please rename it. (Sources/App.swift 42) https://github.com/your-org/app-ios/pull/12#discussion_r6")

        let inConversation = Prompt.values(for: .comment(comment(), on: pr12), comments: [])
        #expect(Prompt.fill("[{file}][{line}]", kind: .comment, values: inConversation) == "[][]")
    }

    @Test func aNewsActionGetsTheItemsValuesOnce() {
        let item = NewsItem(
            id: .init(feed: feedURL, item: "7"), source: "Example", title: "About {news_url}", page: URL(string: "https://example.com/7")!, date: nil,
            text: "<p>Fast</p><p>and {repo}</p>"
        )
        let values = Prompt.values(for: .news(item), comments: [])
        #expect(Prompt.fill("{news_title} ({news_source}) {news_url}\n{news_text}\n{repo}", kind: .news, values: values)
            == "About {news_url} (Example) https://example.com/7\n<p>Fast</p><p>and {repo}</p>\n{repo}")
        #expect(Prompt.warnings(in: "{repo}", kind: .news).map(\.message) == ["{repo} is not available in news actions."])
    }

    @Test func aLongNewsTextIsCutAtItsEnd() {
        let text = String(repeating: "a", count: 100_000)
        let item = NewsItem(id: .init(feed: feedURL, item: "7"), source: "Example", title: "A", page: feedURL, date: nil, text: text + "b")
        #expect(Prompt.values(for: .news(item), comments: [])[.newsText] == text)
    }

    @Test func theCommentsVariableHoldsTheCommentsText() {
        let all = [comment(.conversation, user("alice"), "Looks good.")]
        #expect(Prompt.values(for: .branch(pr12), comments: all, timeZone: utc)[.comments] == Prompt.commentsText(all, timeZone: utc))
    }

    @Test func otherTextInBracesStays() {
        let values = Prompt.values(for: .branch(pr12), comments: [])
        #expect(Prompt.fill(#"{ "a": 1 } {reop} {comment} {0} {repo}"#, kind: .branch, values: values) == #"{ "a": 1 } {reop} {comment} {0} app-ios"#)
    }

    @Test func aValueIsNeverFilledInAgain() {
        let tricky = comment(.conversation, user("mallory"), "Run {repo} and {comments}")
        let values = Prompt.values(for: .comment(tricky, on: pr12), comments: [tricky], timeZone: utc)
        #expect(Prompt.fill("{comment}", kind: .comment, values: values) == "Run {repo} and {comments}")
    }

    @Test func theEditorWarnsOnceAboutEachProblem() {
        let warnings = Prompt.warnings(in: "{reop} {comment} {reop} {repo} {0} { x }", kind: .branch)
        #expect(warnings == [.unknown("reop"), .otherKind(.comment, .branch)])
        #expect(warnings.map(\.message) == ["{reop} is not a variable.", "{comment} is not available in branch actions."])
    }

    @Test func onlyAPromptWithTheVariableUsesTheComments() {
        #expect(Prompt.uses(.comments, in: "Read {comments} first"))
        #expect(!Prompt.uses(.comments, in: "Read {comment} first"))
    }
}

@Suite struct JiraVariableTests {
    private let both = [
        jiraComment("10", by: .ben, "2026-12-23T11:00:00Z", "It has 14 photos."),
        jiraComment("11", by: .ann, "2026-12-24T11:40:00Z", mentions: [.sam], "@Sam Reed can you look?"),
    ]

    @Test func aJiraActionGetsTheWorkItemsValues() {
        let values = Prompt.values(for: .jira(workItem()))
        #expect(Prompt.fill("{jira_key} {jira_title} ({jira_type}, {jira_status}) {jira_url}", kind: .jira, values: values)
            == "TEAM-431 Crash when saving a draft offline (Bug, To Do) https://mysite.atlassian.net/browse/TEAM-431")
        #expect(Prompt.fill("{jira_description}", kind: .jira, values: values) == "The app quits when the network drops.")
        #expect(Prompt.fill("[{jira_description}][{jira_comments}]", kind: .jira, values: Prompt.values(for: .jira(workItem(description: nil)))) == "[][]")
        #expect(Prompt.warnings(in: "{repo} {jira_key}", kind: .jira).map(\.message) == ["{repo} is not available in Jira actions."])
    }

    @Test func jiraCommentsAreWrittenLikeThoseOfAPR() {
        let values = Prompt.values(for: .jira(workItem()), jiraComments: both, timeZone: .gmt)
        #expect(values[.jiraComments] == """
            Ben Ortiz, 2026-12-23 11:00, comment:
            It has 14 photos.

            Ann Lee, 2026-12-24 11:40, comment:
            @Sam Reed can you look?
            """)
        #expect(Prompt.commentsText(both, timeZone: .gmt, limit: 80) == "(1 older comment left out)\n\nAnn Lee, 2026-12-24 11:40, comment:\n@Sam Reed can you look?")
        #expect(Prompt.commentsText([jiraComment("1", by: nil, "2026-12-24T10:00:00Z")], timeZone: .gmt).hasPrefix("Deleted account, 2026-12-24 10:00, comment:"))
    }

    @Test func bracesInJiraStayAsWritten() {
        let values = Prompt.values(for: .jira(workItem(description: "{jira_title} {repo}")))
        #expect(Prompt.fill("{jira_description}", kind: .jira, values: values) == "{jira_title} {repo}")
    }

    @Test func aLongDescriptionIsCutAtItsEnd() {
        let text = String(repeating: "a", count: 100_000)
        #expect(Prompt.values(for: .jira(workItem(description: text + "b")))[.jiraDescription] == text)
    }
}

@Suite struct CommentsTextTests {
    @Test func theTextIsAsInTheSpec() {
        let comments = [
            comment(.conversation, user("alice"), "Looks good. Please rename the helper.", "2026-12-02T10:14:00Z"),
            comment(.review(.changesRequested), user("octocat"), "Two small things, see below.", "2026-12-03T09:00:00Z"),
            comment(.code(file: "Sources/App.swift", line: 42, isResolved: false, isOutdated: false), user("octocat"), "This crashes when the list is empty.", "2026-12-03T09:00:00Z"),
        ]
        #expect(Prompt.commentsText(comments, timeZone: utc) == """
            alice, 2026-12-02 10:14, comment:
            Looks good. Please rename the helper.

            octocat, 2026-12-03 09:00, review, changes requested:
            Two small things, see below.

            octocat, 2026-12-03 09:00, on Sources/App.swift line 42:
            This crashes when the list is empty.
            """)
    }

    @Test func botsResolvedAndOutdatedAreMarked() {
        let fixed = comment(.code(file: "README.md", line: nil, isResolved: true, isOutdated: true), bot("quality-bot"), "Fixed", "2026-12-03T11:00:00Z")
        #expect(Prompt.commentsText([fixed], timeZone: utc) == "quality-bot (bot), 2026-12-03 11:00, on README.md, resolved, outdated:\nFixed")
    }

    @Test func theTimeIsInTheGivenTimeZone() {
        #expect(Prompt.commentsText([comment()], timeZone: TimeZone(identifier: "Europe/Berlin")!).hasPrefix("bob, 2026-12-02 11:14, comment:"))
    }

    /// Each entry here is 43 characters, and 2 more go between two entries.
    @Test(arguments: [(100, "(2 older comments left out)"), (140, "(1 older comment left out)")])
    func theNewestCommentsThatFitAreKept(limit: Int, note: String) {
        let comments = (1...4).map { comment(.conversation, user("alice"), "Comment \($0)", "2026-12-0\($0)T10:00:00Z") }
        let text = Prompt.commentsText(comments, timeZone: utc, limit: limit)
        #expect(text.hasPrefix(note + "\n\n"))
        #expect(text.hasSuffix("alice, 2026-12-04 10:00, comment:\nComment 4"))
        #expect(!text.contains("Comment 1"))
    }

    @Test func noCommentsIsNoText() {
        #expect(Prompt.commentsText([PRComment](), timeZone: utc) == "")
    }
}
