import Foundation

/// A prompt the person writes once, to run with Claude Code on a repository, on the branch of a
/// PR, on a comment of a PR, on a news item, on a work item, or on an event.
public struct Action: Codable, Hashable, Identifiable, Sendable {
    /// What an action runs on.
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case repository, branch, comment, news, jira, event

        public var title: String {
            switch self {
            case .repository: "Repository"
            case .branch: "Branch"
            case .comment: "Comment"
            case .news: "News"
            case .jira: "Jira"
            case .event: "Event"
            }
        }
    }

    public var id: UUID
    public var name: String
    public var kind: Kind
    public var prompt: String

    public init(id: UUID = UUID(), name: String, kind: Kind, prompt: String) {
        self.id = id
        self.name = name
        self.kind = kind
        self.prompt = prompt
    }

    /// What the list and the menus show.
    public var title: String { name.isBlank ? "Untitled Action" : name }
}
