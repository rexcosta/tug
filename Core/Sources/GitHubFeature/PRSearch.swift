import Foundation
import GHWrapper
import Observation
import Shared

/// The search in all of GitHub that fills the widgets of the dashboard. It is apart from what the window reads: that is one whole account, which
/// costs much more.
@MainActor @Observable
final class PRSearch {
    /// What the last good search found.
    private(set) var found: FoundPRs?
    /// Whether the last search found no `gh`, or no login. The window looks for them itself.
    private(set) var needsSetup = false
    /// Why the last search failed, as a whole sentence.
    private(set) var problem: String?

    private var task: Task<Void, Never>?
    @ObservationIgnored private let client: GitHubClient
    @ObservationIgnored private let now: () -> Date

    init(client: GitHubClient, now: @escaping () -> Date) {
        self.client = client
        self.now = now
    }

    /// What a widget shows of it. `text` is for when there is nothing.
    func state(of prs: KeyPath<FoundPRs, [FoundPR]>, orEmpty text: String) -> WidgetState {
        if needsSetup { return .needsTool("the GitHub CLI") }
        guard let found else { return .loading }
        return found[keyPath: prs].isEmpty ? .empty(text) : .ready
    }

    /// The dashboard refreshes both widgets at the same moment. So a call during a search waits for that one.
    func refresh() async {
        if let task { return await task.value }
        let task = Task {
            await load()
            self.task = nil
        }
        self.task = task
        await task.value
    }

    private func load() async {
        do {
            found = try await client.search(now: now())
            (needsSetup, problem) = (false, nil)
        } catch GitHubError.ghMissing, GitHubError.loggedOut {
            // The next login can be another one, which has other PRs.
            (needsSetup, problem, found) = (true, nil, nil)
        } catch {
            let reason = describe(error)
            (needsSetup, problem) = (false, "Can’t read GitHub: \(reason)\(reason.hasSuffix(".") ? "" : ".")")
        }
    }
}
