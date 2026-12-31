import Foundation

/// A name in braces that a prompt can hold. The app fills it in when the action runs.
public enum Variable: String, CaseIterable, Sendable {
    case owner, repo, repoURL = "repo_url"
    case branch, baseBranch = "base_branch", prNumber = "pr_number", prTitle = "pr_title", prURL = "pr_url", prAuthor = "pr_author"
    case comments, commenter, comment, commentURL = "comment_url", file, line
    case newsTitle = "news_title", newsURL = "news_url", newsSource = "news_source", newsText = "news_text"
    case jiraKey = "jira_key", jiraTitle = "jira_title", jiraType = "jira_type", jiraStatus = "jira_status", jiraURL = "jira_url"
    case jiraDescription = "jira_description", jiraComments = "jira_comments"
    case eventTitle = "event_title", eventTime = "event_time", eventPlace = "event_place", eventNotes = "event_notes"

    /// The variable as the prompt holds it: `{repo_url}`.
    public var token: String { "{\(rawValue)}" }

    /// What the variable holds, for the person who writes a prompt.
    public var summary: String {
        switch self {
        case .owner: "The user or organization that owns the repository, such as your-org"
        case .repo: "The repository’s name, such as app-ios"
        case .repoURL: "The repository’s address on GitHub"
        case .branch: "The PR’s branch"
        case .baseBranch: "The branch the PR merges into"
        case .prNumber: "The PR’s number"
        case .prTitle: "The PR’s title"
        case .prURL: "The PR’s address on GitHub"
        case .prAuthor: "The login of the PR’s author"
        case .comments: "All comments of the PR as text, oldest first"
        case .commenter: "The login of the person or bot who wrote the comment"
        case .comment: "The full text of the comment"
        case .commentURL: "The comment’s address on GitHub"
        case .file: "For a comment on code, the file’s path; otherwise empty"
        case .line: "For a comment on code, the line; otherwise empty"
        case .newsTitle: "The title of the news item"
        case .newsURL: "The address of its page"
        case .newsSource: "The name of its source, such as Swift.org"
        case .newsText: "The text of the item, as its source sent it"
        case .jiraKey: "The work item’s key, such as TEAM-431"
        case .jiraTitle: "The work item’s title"
        case .jiraType: "The work item’s type, such as Bug"
        case .jiraStatus: "The work item’s status, such as In Progress"
        case .jiraURL: "The work item’s address in Jira"
        case .jiraDescription: "The text of its description, or nothing without one"
        case .jiraComments: "Its newest 100 comments as text, oldest first"
        case .eventTitle: "The title of the event"
        case .eventTime: "When it is, such as 2027-01-14 16:00 to 16:30"
        case .eventPlace: "Its place, or nothing without one"
        case .eventNotes: "Its notes, or nothing without any"
        }
    }

    /// The variables an action of this kind can use, in the order of `allCases`.
    public static func available(for kind: Action.Kind) -> [Variable] {
        allCases.filter { $0.kinds.contains(kind) }
    }

    private var kinds: Set<Action.Kind> {
        switch self {
        case .owner, .repo, .repoURL: [.repository, .branch, .comment]
        case .branch, .baseBranch, .prNumber, .prTitle, .prURL, .prAuthor, .comments: [.branch, .comment]
        case .commenter, .comment, .commentURL, .file, .line: [.comment]
        case .newsTitle, .newsURL, .newsSource, .newsText: [.news]
        case .jiraKey, .jiraTitle, .jiraType, .jiraStatus, .jiraURL, .jiraDescription, .jiraComments: [.jira]
        case .eventTitle, .eventTime, .eventPlace, .eventNotes: [.event]
        }
    }
}
