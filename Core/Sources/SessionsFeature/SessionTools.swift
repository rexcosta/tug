import Foundation

/// What the store asks of this Mac.
protocol SessionTools: Sendable {
    /// The open sessions, each with its place. `claude` is the path of the command.
    func sessions(claude: String) async throws(SessionError) -> [ClaudeSession]
    /// Brings the tab of a session, or its app, to the front.
    func show(_ place: SessionPlace) async -> ShowAnswer
}

enum ShowAnswer: Equatable, Sendable {
    case shown
    /// The tab isn't there anymore, or nobody answered the question of macOS. Terminal is in front then.
    case gone
    /// macOS doesn't let Tug control Terminal. It is in front then, too.
    case notAllowed
}

// MARK: - Where a session runs

/// What macOS knows about the processes of this Mac.
struct ProcessFacts: Sendable {
    /// Who started it. Nil when it is gone.
    var parent: @Sendable (Int32) -> Int32?
    /// The device of its terminal, such as "/dev/ttys004".
    var tty: @Sendable (Int32) -> String?
    /// The app that it is. Nil for everything else, and for a helper of an app.
    var app: @Sendable (Int32) -> HostApp?
}

/// An app with a symbol in the Dock.
struct HostApp: Equatable, Sendable {
    let id: String?
    let url: URL

    /// As in the Finder. Some apps give macOS another one: for it, Visual Studio Code is "Code".
    var name: String { url.deletingPathExtension().lastPathComponent }
}

/// The app in which a process runs: the nearest one among those that started it. Nil when there is none, as in tmux.
func place(of pid: Int32, in facts: ProcessFacts) -> SessionPlace? {
    var next = facts.parent(pid)
    // Not without an end: when a process ends, another one can get its number, and then this could go round in a circle.
    for _ in 1...32 {
        guard let parent = next, parent > 1 else { return nil }
        if let app = facts.app(parent) {
            return SessionPlace(app: app.name, url: app.url, tab: app.id == "com.apple.Terminal" ? facts.tty(pid) : nil)
        }
        next = facts.parent(parent)
    }
    return nil
}
