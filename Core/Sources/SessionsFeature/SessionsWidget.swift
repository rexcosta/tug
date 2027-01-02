import Shared
import SwiftUI

/// "Which session of Claude Code waits for me?" All that are open, and those that wait for the person first.
public struct SessionsWidget: DashboardWidget {
    let sessions: SessionStore

    public init(sessions: SessionStore) { self.sessions = sessions }

    public var id: String { "sessions.open" }
    public var title: String { "Claude Sessions" }
    public var symbol: String { "asterisk" }
    public var windowID: String? { SessionsWindow.id }

    public var state: WidgetState {
        if sessions.claude.isMissing { return .needsTool("Claude Code") }
        guard sessions.hasRead else { return .loading }
        return sessions.sessions.isEmpty ? .empty("No Claude Code session is open.") : .ready
    }
    public var content: some View { SessionsCard(sessions: sessions) }

    public var problem: String? { sessions.problem }
    public var readAt: Date? { sessions.readAt }
    /// The window reads every 3 seconds. A look for a `claude` that is missing can start the person's login shell, so it comes less often.
    public var refreshInterval: Duration? { sessions.claude.isMissing ? .seconds(60) : .seconds(5) }
    public func refresh() async { await sessions.look() }
    public var isQuick: Bool { true }
}

private struct SessionsCard: View {
    @Environment(\.widgetWindow) private var window
    let sessions: SessionStore

    var body: some View {
        WidgetRows(sessions.sessions) { session in
            // Straight to its tab, because that is where the person answers.
            WidgetRow { sessions.show(session) { window?.open() } } label: { SessionLabel(session: session) }
                .help(session.help)
                .contextMenu { SessionMenu(session: session, sessions: sessions) { window?.open() } }
        }
    }
}
