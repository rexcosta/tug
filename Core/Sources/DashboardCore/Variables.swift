import Foundation

/// A name in braces that a prompt can hold. The app fills it in when the action runs.
public enum Variable: String, CaseIterable, Sendable {
    case owner, repo, repoURL = "repo_url"
    case branch, baseBranch = "base_branch", prNumber = "pr_number", prTitle = "pr_title", prURL = "pr_url", prAuthor = "pr_author"
    case comments, commenter, comment, commentURL = "comment_url", file, line
    case newsTitle = "news_title", newsURL = "news_url", newsSource = "news_source", newsText = "news_text"
    case jiraKey = "jira_key", jiraTitle = "jira_title", jiraType = "jira_type", jiraStatus = "jira_status", jiraURL = "jira_url"
    case jiraDescription = "jira_description", jiraComments = "jira_comments"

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
        }
    }
}

/// What an action runs on: a repository, the branch of a PR, a comment of a PR, a news item, or a work item in Jira.
public enum ActionTarget: Hashable, Sendable {
    case repository(owner: String, name: String, url: URL)
    case branch(PullRequest)
    case comment(PRComment, on: PullRequest)
    case news(NewsItem)
    case jira(Tracker.WorkItem)

    public var kind: Action.Kind {
        switch self {
        case .repository: .repository
        case .branch: .branch
        case .comment: .comment
        case .news: .news
        case .jira: .jira
        }
    }

    public var pr: PullRequest? {
        switch self {
        case .repository, .news, .jira: nil
        case .branch(let pr), .comment(_, let pr): pr
        }
    }

    /// Where Terminal opens for it.
    public var folder: ActionFolder {
        switch self {
        case .repository(let owner, let name, let url):
            return .repository(owner: owner, name: name, url: url)
        case .branch(let pr), .comment(_, let pr):
            // The address of a PR is the one of its repository with `/pull/<number>` at the end.
            let address = pr.url.deletingLastPathComponent().deletingLastPathComponent().absoluteString
            let url = URL(string: address.hasSuffix("/") ? String(address.dropLast()) : address) ?? pr.url
            return .repository(owner: pr.owner, name: pr.repo, url: url)
        case .news:
            return .news
        case .jira(let item):
            return .jira(site: item.url.host() ?? "", project: item.key.project)
        }
    }
}

/// Something in a prompt that the app will not fill in.
public enum PromptWarning: Hashable, Sendable {
    /// A word in braces that is no variable: `{reop}`.
    case unknown(String)
    /// A variable that actions of this kind don't have: `{comment}` in a branch action.
    case otherKind(Variable, Action.Kind)

    public var message: String {
        switch self {
        case .unknown(let name): "{\(name)} is not a variable."
        // Jira is a name.
        case .otherKind(let variable, let kind): "\(variable.token) is not available in \(kind == .jira ? kind.title : kind.title.lowercased()) actions."
        }
    }
}

/// Fills the variables of a prompt in.
public enum Prompt {
    /// The most characters that the comments of a PR or a work item, its description, or the text of a news item can have
    /// in a prompt. It keeps the command that starts Claude within the limits of macOS.
    public static let textLimit = 100_000

    /// The values of the target's variables. `comments` are those of its PR, for `{comments}`, and `jiraComments` those of its work item,
    /// for `{jira_comments}`.
    public static func values(
        for target: ActionTarget, comments: [PRComment] = [], jiraComments: [Tracker.Comment] = [], timeZone: TimeZone = .current
    ) -> [Variable: String] {
        var values: [Variable: String] = [:]

        if case .repository(let owner, let name, let url) = target.folder {
            values[.owner] = owner
            values[.repo] = name
            values[.repoURL] = url.absoluteString
        }

        if let pr = target.pr {
            values[.branch] = pr.branch
            values[.baseBranch] = pr.baseBranch
            values[.prNumber] = String(pr.number)
            values[.prTitle] = pr.title
            values[.prURL] = pr.url.absoluteString
            values[.prAuthor] = pr.author.login
            values[.comments] = commentsText(comments, timeZone: timeZone)
        }

        if case .comment(let comment, _) = target {
            values[.commenter] = comment.author.login
            values[.comment] = comment.body
            values[.commentURL] = comment.url.absoluteString
            if case .code(let file, let line, _, _) = comment.kind {
                values[.file] = file
                values[.line] = line.map(String.init) ?? ""
            }
        }

        if case .news(let item) = target {
            values[.newsTitle] = item.title
            values[.newsURL] = item.page.absoluteString
            values[.newsSource] = item.source
            values[.newsText] = String(item.text.prefix(textLimit))
        }

        if case .jira(let item) = target {
            values[.jiraKey] = item.key.description
            values[.jiraTitle] = item.summary
            values[.jiraType] = item.type
            values[.jiraStatus] = item.status.name
            values[.jiraURL] = item.url.absoluteString
            values[.jiraDescription] = item.description.map { String($0.prefix(textLimit)) }
            values[.jiraComments] = commentsText(jiraComments, timeZone: timeZone)
        }

        return values
    }

    /// Puts each variable of the kind in place, once: a value is never read for variables again,
    /// so text from GitHub, Jira or a website, such as `{repo}` in a comment, stays as written. A variable without a
    /// value becomes empty; all other text in braces stays.
    public static func fill(_ prompt: String, kind: Action.Kind, values: [Variable: String]) -> String {
        let available = Set(Variable.available(for: kind))

        return prompt.replacing(placeholder) { match in
            guard let variable = Variable(rawValue: String(match.output.1)), available.contains(variable) else {
                return String(match.output.0)
            }
            return values[variable] ?? ""
        }
    }

    /// Each problem once, in the order of its first use.
    public static func warnings(in prompt: String, kind: Action.Kind) -> [PromptWarning] {
        var warnings: [PromptWarning] = []

        for match in prompt.matches(of: placeholder) {
            let name = String(match.output.1)
            let warning: PromptWarning? =
                if let variable = Variable(rawValue: name) {
                    Variable.available(for: kind).contains(variable) ? nil : .otherKind(variable, kind)
                } else {
                    .unknown(name)
                }
            if let warning, !warnings.contains(warning) { warnings.append(warning) }
        }

        return warnings
    }

    public static func uses(_ variable: Variable, in prompt: String) -> Bool {
        prompt.contains(variable.token)
    }

    /// The comments as text, in the order given: oldest first, as `GitHubClient.comments(of:)`
    /// returns them. Only the newest that fit in `limit` characters stay.
    public static func commentsText(_ comments: [PRComment], timeZone: TimeZone, limit: Int = textLimit) -> String {
        text(comments.map(Entry.init), timeZone, limit)
    }

    /// The same for the comments of a work item.
    public static func commentsText(_ comments: [Tracker.Comment], timeZone: TimeZone, limit: Int = textLimit) -> String {
        text(comments.map { Entry(who: $0.authorName, at: $0.createdAt, what: "comment", body: $0.body) }, timeZone, limit)
    }

    private static func text(_ entries: [Entry], _ timeZone: TimeZone, _ limit: Int) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"

        var kept: [String] = []
        var length = 0
        for entry in entries.reversed().map({ "\($0.who), \(formatter.string(from: $0.at)), \($0.what):\n\($0.body)" }) {
            let added = entry.count + (kept.isEmpty ? 0 : 2)
            guard length + added <= limit else { break }
            kept.append(entry)
            length += added
        }

        let text = kept.reversed().joined(separator: "\n\n")
        let leftOut = entries.count - kept.count
        guard leftOut > 0 else { return text }

        let note = leftOut == 1 ? "(1 older comment left out)" : "(\(leftOut) older comments left out)"
        return text.isEmpty ? note : "\(note)\n\n\(text)"
    }

    private static var placeholder: Regex<(Substring, Substring)> { /\{([A-Za-z_][A-Za-z0-9_]*)\}/ }

    /// What the text says about a comment.
    fileprivate struct Entry {
        let who: String
        let at: Date
        let what: String
        let body: String
    }
}

extension Prompt.Entry {
    fileprivate init(_ comment: PRComment) {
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
