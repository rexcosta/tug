import Foundation

/// What an action runs on, such as a PR or a news item. Its feature makes it, and knows what the variables hold.
public struct ActionTarget: Sendable {
    /// Which actions and which variables it has.
    public let kind: Action.Kind
    /// Where Terminal opens for it.
    public let folder: ActionFolder
    /// The values for a prompt with these variables. It runs only once an action does, so this is the place to read something, and only what
    /// the prompt uses. What it throws is the whole sentence that the person sees, as an `ActionProblem`.
    public let values: @MainActor @Sendable (_ used: Set<Variable>) async throws -> [Variable: String]

    public init(
        kind: Action.Kind, folder: ActionFolder,
        values: @escaping @MainActor @Sendable (_ used: Set<Variable>) async throws -> [Variable: String]
    ) {
        self.kind = kind
        self.folder = folder
        self.values = values
    }
}

/// What an action needs a folder for.
public enum ActionFolder: Hashable, Sendable {
    /// The person's own copy of a repository.
    case repository(owner: String, name: String, url: URL)
    /// One for all news items, because they have no repository.
    case news
    /// One for each project in Jira, because a project mostly has code of its own.
    case jira(site: String, project: String)
    /// One for all events, because they have no repository either.
    case events
}

/// Why an action can't run, as a whole sentence.
public struct ActionProblem: LocalizedError, Equatable {
    public let errorDescription: String?

    public init(_ text: String) { errorDescription = text }
}
