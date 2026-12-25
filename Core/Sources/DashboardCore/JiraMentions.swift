import Foundation

/// A work item with comments that mention a person: one row under Mentions.
public struct JiraMention: Hashable, Identifiable, Sendable {
    public let item: Tracker.WorkItem
    /// Those that mention the person, oldest first. Never empty.
    public let comments: [Tracker.Comment]
    /// When the person wrote their last comment on it.
    let answeredAt: Date?

    /// Of all the comments, only those count that were written after `cutoff`, however late they were edited. Nil when none does.
    init?(_ item: Tracker.WorkItem, _ all: [Tracker.Comment], of person: Tracker.User.ID, since cutoff: Date) {
        comments = all.filter { $0.mentions.contains(person) && $0.createdAt >= cutoff }.sorted { $0.createdAt < $1.createdAt }
        guard !comments.isEmpty else { return nil }
        self.item = item
        answeredAt = all.filter { $0.author?.id == person }.map(\.createdAt).max()
    }

    public var id: Tracker.WorkItemKey { item.key }
    public var newest: Tracker.Comment { comments[comments.count - 1] }
    /// The page of the work item, open at the newest mention.
    public var url: URL { item.url.appending(queryItems: [URLQueryItem(name: "focusedCommentId", value: newest.id)]) }
}

extension [JiraMention] {
    /// At the same second, the key decides, so that rows never jump.
    var newestFirst: [JiraMention] { sorted { ($0.newest.createdAt, $1.id) > ($1.newest.createdAt, $0.id) } }
}

extension Tracker.Comment {
    public var authorName: String { author?.name ?? "Deleted account" }
}

/// Which mentions the person has read, for one login of `acli`.
struct MentionMarks: Codable, Equatable {
    struct Mark: Codable, Equatable {
        var isRead: Bool
        var at: Date
    }

    /// When Tug first read this login. Mentions from before count as read, or the first look would show a month of dots.
    let since: Date
    private(set) var marks: [Tracker.Comment.ID: Mark] = [:]
    /// When the person last opened a work item in the browser or from a reminder, by its key. Like someone who writes on it, they have
    /// seen what was there.
    private(set) var openedAt: [String: Date] = [:]

    init(since: Date) { self.since = since }

    func isNew(_ mention: JiraMention) -> Bool {
        let seenAt = max(mention.answeredAt ?? .distantPast, openedAt[mention.id.description] ?? .distantPast)
        return mention.comments.contains { comment in
            // Who writes on the work item has seen what was there, also what they marked as unread before.
            if let mark = marks[comment.id] { return !mark.isRead && seenAt <= mark.at }
            return comment.createdAt > since && seenAt < comment.createdAt
        }
    }

    mutating func set(isRead: Bool, _ mention: JiraMention, at now: Date) {
        for comment in mention.comments { marks[comment.id] = Mark(isRead: isRead, at: now) }
    }

    mutating func open(_ key: String, at time: Date) { openedAt[key] = time }

    /// A mark is never older than its comment. So when the mark is older than a mention can be, the comment is too.
    mutating func forget(before cutoff: Date) {
        marks = marks.filter { $0.value.at >= cutoff }
        openedAt = openedAt.filter { $0.value >= cutoff }
    }
}
