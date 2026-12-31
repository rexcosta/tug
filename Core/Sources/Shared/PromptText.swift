import Foundation

/// Text that someone else wrote, for a prompt.
public enum PromptText {
    /// The most characters that the comments of a PR or a work item, its description, the text of a news item, or the notes
    /// of an event can have in a prompt. It keeps the command that starts Claude within the limits of macOS.
    public static let limit = 100_000

    /// What the text says about a comment.
    public struct Comment: Sendable {
        let who: String
        let at: Date
        let what: String
        let body: String

        public init(who: String, at: Date, what: String = "comment", body: String) {
            self.who = who
            self.at = at
            self.what = what
            self.body = body
        }
    }

    /// The comments in the order given: oldest first. Only the newest that fit in `limit` characters stay.
    public static func comments(_ comments: [Comment], timeZone: TimeZone, limit: Int = limit) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"

        var kept: [String] = []
        var length = 0
        for entry in comments.reversed().map({ "\($0.who), \(formatter.string(from: $0.at)), \($0.what):\n\($0.body)" }) {
            let added = entry.count + (kept.isEmpty ? 0 : 2)
            guard length + added <= limit else { break }
            kept.append(entry)
            length += added
        }

        let text = kept.reversed().joined(separator: "\n\n")
        let leftOut = comments.count - kept.count
        guard leftOut > 0 else { return text }

        let note = leftOut == 1 ? "(1 older comment left out)" : "(\(leftOut) older comments left out)"
        return text.isEmpty ? note : "\(note)\n\n\(text)"
    }
}
