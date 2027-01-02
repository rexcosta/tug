import Foundation
import Observation
import Shared

/// The sessions of Claude Code that are open on this Mac. It reads them while someone can see the window, and when the card on the dashboard asks.
@MainActor @Observable
public final class SessionStore {
    static let pause: Duration = .seconds(3)
    /// A reading that is younger than this is new enough for the card, such as one of the window.
    static let fresh: TimeInterval = 2
    /// An update takes `claude` away for a moment. So this long after a good reading, Tug doesn't say yet that it is gone.
    static let patience: TimeInterval = 30
    /// How often a reading also asks whether the plugin for the steps is on. That is one more command.
    static let pluginPause: TimeInterval = 60
    static let failure = "Claude Code couldn’t list its sessions. Update it with “claude update” in Terminal, and try again."
    static let notAllowed = "macOS doesn’t let Tug control Terminal, so Tug can’t choose the tab. You can allow it in System Settings > Privacy & Security > Automation."

    /// What the right side shows. The card can choose one before the window opens.
    var selectedID: ClaudeSession.ID?
    /// Whether someone can see the window. The window says so.
    var isVisible = false {
        didSet { poll.isOn = isVisible }
    }

    /// In the order of the list.
    private(set) var sessions: [ClaudeSession] = []
    /// Whether Claude Code has answered. Until then, an empty list says nothing.
    private(set) var hasRead = false
    /// Why the last reading failed. What an earlier one found stays.
    private(set) var problem: String?
    /// What Claude Code said about that.
    private(set) var problemDetail: String?
    /// The last reading that was good.
    private(set) var readAt: Date?
    /// Whether macOS refused when Tug wanted to show a tab. Until Terminal shows one.
    private(set) var isNotAllowed = false
    /// How many wait for a reading.
    private var askers = 0

    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var isShowing = false
    /// When a reading last asked about the plugin. Nil when the next one has to.
    @ObservationIgnored private var askedAboutPluginAt: Date?
    @ObservationIgnored private lazy var poll = Poll { [wait] in await wait(Self.pause) } read: { [weak self] in await self?.read() }

    let steps: StepsStore
    @ObservationIgnored let claude: any ClaudeFinding
    @ObservationIgnored private let tools: any SessionTools
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let wait: @MainActor (Duration) async -> Void

    /// With this Mac.
    public convenience init(claude: any ClaudeFinding) {
        self.init(
            claude: claude, tools: LiveSessions(), steps: StepsStore(tools: StepsPlugin()), now: Date.init, wait: { try? await Task.sleep(for: $0) }
        )
    }

    init(
        claude: any ClaudeFinding, tools: any SessionTools, steps: StepsStore, now: @escaping () -> Date,
        wait: @escaping @MainActor (Duration) async -> Void
    ) {
        self.claude = claude
        self.tools = tools
        self.steps = steps
        self.now = now
        self.wait = wait
    }

    var selected: ClaudeSession? { sessions.first { $0.id == selectedID } }

    // MARK: The window

    func opened() {
        (isOpen, isVisible) = (true, true)
        // The person may have installed it since the last look.
        if claude.isMissing { cameToFront() }
    }

    func closed() { (isOpen, isVisible, selectedID) = (false, false, nil) }

    /// The person may have answered a session meanwhile, or changed something in `/plugin`.
    func cameToFront() {
        askedAboutPluginAt = nil
        Task { await ask() }
    }

    // MARK: The dashboard

    /// Reads for the card, also while the window is closed.
    func look() async {
        if problem == nil, isNew(readAt, for: Self.fresh) { return }
        await poll.now()
    }

    // MARK: Reading

    /// Whether the person waits for an answer. The readings every 3 seconds don't count.
    var isReading: Bool { askers > 0 }

    /// For the person, who wants to see now what is there.
    public func refresh() {
        askers += 1
        Task {
            await ask()
            askers -= 1
        }
    }

    /// Also asks the person's login shell for a `claude` that is missing.
    private func ask() async {
        await claude.checkIfMissing()
        await poll.now()
    }

    private func read() async {
        // A check can start the person's login shell, which takes seconds. So while `claude` is missing, the readings look only in the folders.
        if !claude.hasChecked { await claude.check() } else if claude.path == nil { claude.checkFolders() }
        switch await answer() {
        // Without `claude`. Or it went a moment ago, and the next reading looks again.
        case nil, .failure(.noCommand): break
        case .success(let found):
            (sessions, hasRead, readAt, problem, problemDetail) = (found, true, now(), nil, nil)
            // The card reads too, but it selects nothing: the window starts with the one that is the first then.
            if isOpen, selected == nil { selectedID = found.first?.id }
            await readSteps()
        case .failure(.failed(let words)):
            (problem, problemDetail) = (Self.failure, words.isEmpty ? nil : words)
        }
    }

    private func readSteps() async {
        // The person can turn it off in `/plugin`, and then the last step would stay.
        if !isNew(askedAboutPluginAt, for: Self.pluginPause), let path = claude.path {
            askedAboutPluginAt = now()
            await steps.check(claude: path)
        }
        await steps.read(sessions)
    }

    /// Nil without `claude`. When it isn't where it was, such as after an update, Tug looks for it and asks once more.
    private func answer() async -> Result<[ClaudeSession], SessionError>? {
        guard let path = claude.path else { return nil }
        let first = await ask(path)
        guard first == .failure(.noCommand) else { return first }
        if !claude.checkFolders() {
            if isNew(readAt, for: Self.patience) { return nil }
            await claude.check()
        }
        guard let path = claude.path else { return nil }
        return await ask(path)
    }

    /// Whether this was less than so many seconds ago. Someone can set the clock back.
    private func isNew(_ date: Date?, for seconds: TimeInterval) -> Bool {
        guard let date else { return false }
        return (0..<seconds).contains(now().timeIntervalSince(date))
    }

    private func ask(_ claude: String) async -> Result<[ClaudeSession], SessionError> {
        await attempt { [tools] () async throws(SessionError) in try await tools.sessions(claude: claude) }
    }

    // MARK: The steps

    /// What a session is doing, with its last step when Tug knows that.
    func words(of session: ClaudeSession) -> String {
        guard let notes = steps[session] else { return session.words }
        if session.needsOK, let question = notes.question { return "\(session.words): \(question)" }
        return session.group == .working ? notes.current ?? session.words : session.words
    }

    /// The person said yes to this question.
    func accept(_ question: StepsStore.Question) async {
        guard let path = claude.path else { return }
        switch question {
        case .on: await steps.turnOn(claude: path)
        case .off: await steps.turnOff(claude: path)
        }
    }

    // MARK: Showing one

    /// Brings the tab of a session to the front, or its app. False when Tug's window has to say something. It has that session selected then.
    func show(_ session: ClaudeSession) async -> Bool {
        guard let place = session.place else {
            selectedID = session.id
            return false
        }
        // The first click waits while macOS asks the person something.
        guard !isShowing else { return true }
        isShowing = true
        defer { isShowing = false }
        switch await tools.show(place) {
        case .shown:
            // Only Terminal needs the permission.
            if place.tab != nil { isNotAllowed = false }
            return true
        case .gone:
            // Most likely the session is gone too.
            await ask()
            return true
        case .notAllowed:
            (isNotAllowed, selectedID) = (true, session.id)
            return false
        }
    }
}
