import Shared
import SwiftUI

/// The sessions of Claude Code that are open on this Mac.
public struct SessionsWindow: View {
    public static let id = "sessions"

    let sessions: SessionStore

    public init(sessions: SessionStore) { self.sessions = sessions }

    public var body: some View {
        Group {
            if sessions.claude.isMissing {
                ClaudeInstallView(
                    claude: sessions.claude, text: "This window shows the sessions of Claude Code, which isn’t on this Mac yet. Run this in Terminal:"
                )
            } else if sessions.sessions.isEmpty {
                NoSessions()
            } else {
                NavigationSplitView {
                    SessionList()
                        .navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 420)
                } detail: {
                    SessionDetail()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Claude Sessions")
        // Tells ⌘R that this window is in front.
        .focusedSceneValue(sessions)
        .background { WindowWatcher(onVisibility: { sessions.isVisible = $0 }, onFront: { sessions.cameToFront() }) }
        .onAppear { sessions.opened() }
        .onDisappear { sessions.closed() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { sessions.refresh() } label: {
                    if sessions.isReading {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(sessions.isReading)
                .help("Refresh (⌘R). While you can see this window, Tug also reads every 3 seconds.")
            }
        }
        .askingAboutSteps(sessions)
        .environment(sessions)
    }
}

/// Why there is no list.
private struct NoSessions: View {
    @Environment(SessionStore.self) private var sessions

    var body: some View {
        if let problem = sessions.problem {
            ContentUnavailableView {
                Label("Can’t List the Sessions", systemImage: "exclamationmark.triangle")
            } description: {
                // What Claude Code said is the help of the text.
                Text(problem).textSelection(.enabled).help(sessions.problemDetail ?? "")
            } actions: {
                Button("Try Again") { sessions.refresh() }.disabled(sessions.isReading)
            }
        } else if sessions.hasRead {
            ContentUnavailableView(
                "No Claude Code session is open", systemImage: "asterisk", description: Text("To start one, type “claude” in Terminal.")
            )
        } else {
            ProgressView("Looking for sessions…")
        }
    }
}

// MARK: - The list

private struct SessionList: View {
    @Environment(SessionStore.self) private var sessions

    var body: some View {
        List(selection: selection) {
            ForEach(ClaudeSession.Group.allCases, id: \.self) { group in
                let rows = sessions.sessions.filter { $0.group == group }
                if !rows.isEmpty {
                    Section {
                        ForEach(rows) { SessionRow(session: $0).tag($0.id) }
                    } header: {
                        SectionTitle(group.title, detail: rows.count.formatted())
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let problem = sessions.problem { RefreshErrorBar(message: problem, detail: sessions.problemDetail, lastGood: sessions.readAt) }
        }
    }

    /// The right side always shows a session, so the list can't select nothing.
    private var selection: Binding<ClaudeSession.ID?> {
        Binding(get: { sessions.selectedID }, set: { if let id = $0 { sessions.selectedID = id } })
    }
}

private struct SessionRow: View {
    @Environment(SessionStore.self) private var sessions
    let session: ClaudeSession

    var body: some View {
        let words = sessions.words(of: session)

        SessionLabel(session: session, words: words)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(session.help(words))
            .accessibilityElement(children: .combine)
            .contextMenu { SessionMenu(session: session, sessions: sessions) }
    }
}

// MARK: - For the list and the card

/// A session in two lines: its name, and under it the project and what it is doing.
struct SessionLabel: View {
    let session: ClaudeSession
    /// What it is doing.
    let words: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            GroupMark(group: session.group)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.title)
                // Two texts, so that a long project leaves room for what the session is doing.
                HStack(spacing: 0) {
                    Text(session.project)
                    Text(verbatim: " · \(words)")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(session.line(words))
            }
            .lineLimit(1)
        }
    }
}

/// The color of a group. The words next to it say the same.
struct GroupMark: View {
    let group: ClaudeSession.Group

    var body: some View {
        Image(systemName: group.symbol)
            .font(.system(size: 9))
            .rowColor(group.color)
            .accessibilityHidden(true)
    }
}

/// What a right-click on a session has.
struct SessionMenu: View {
    let session: ClaudeSession
    let sessions: SessionStore
    /// Opens the window, which says why no tab came to the front. The window itself needs nothing.
    var openWindow: @MainActor () -> Void = {}

    var body: some View {
        if let place = session.place { Button(place.showTitle) { sessions.show(session, or: openWindow) } }
        Button("Show Folder in Finder") { session.showFolder() }
    }
}

extension ClaudeSession {
    /// "app-ios · Needs your OK"
    func line(_ words: String) -> String { "\(project) · \(words)" }
    /// What the pointer shows, where a name can be too long for its row.
    func help(_ words: String) -> String { "\(title)\n\(line(words))" }

    @MainActor func showFolder() { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: folder)]) }
}

extension SessionPlace {
    /// The title of the button that leads there.
    var showTitle: String { "Show in \(app)" }
}

extension SessionStore {
    /// For a click. Tug's window opens when it has to say why no tab came to the front.
    func show(_ session: ClaudeSession, or openWindow: @escaping @MainActor () -> Void) {
        Task { if await !show(session) { openWindow() } }
    }
}

extension ClaudeSession.Group {
    fileprivate var symbol: String {
        switch self {
        case .needsYou, .working: "circle.fill"
        case .failed: "xmark.circle.fill"
        case .idle: "circle"
        }
    }

    fileprivate var color: Color {
        switch self {
        case .needsYou: .orange
        case .working: .blue
        case .failed: .red
        case .idle: .gray
        }
    }
}
