import Foundation
import JiraWrapper
import Shared

extension ActionFolder {
    /// The one of the project that the work item is in.
    init(_ item: Tracker.WorkItem) { self = .jira(site: item.url.host() ?? "", project: item.key.project) }
}

extension ActionTarget {
    static func jira(_ item: Tracker.WorkItem, comments jira: JiraStore, timeZone: TimeZone = .current) -> ActionTarget {
        ActionTarget(kind: .jira, folder: ActionFolder(item)) { used in
            var values: [Variable: String] = [
                .jiraKey: item.key.description, .jiraTitle: item.summary, .jiraType: item.type, .jiraStatus: item.status.name,
                .jiraURL: item.url.absoluteString,
            ]
            values[.jiraDescription] = item.description.map { String($0.prefix(PromptText.limit)) }
            guard used.contains(.jiraComments) else { return values }
            do throws(Tracker.Error) {
                // Read just before Terminal opens, so the prompt has the latest ones.
                let comments = try await jira.freshComments(of: item)
                values[.jiraComments] = PromptText.comments(comments.map(PromptText.Comment.init), timeZone: timeZone)
            } catch {
                throw ActionProblem("Can’t read the comments of \(item.key): \(error.message)")
            }
            return values
        }
    }
}

extension PromptText.Comment {
    init(_ comment: Tracker.Comment) { self.init(who: comment.authorName, at: comment.createdAt, body: comment.body) }
}
