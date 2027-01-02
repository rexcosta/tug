import Observation

/// What a window needs to know about the `claude` command of Claude Code.
@MainActor public protocol ClaudeFinding: AnyObject, Observable {
    /// Where it is. Nil until a check has found it.
    var path: String? { get }
    var hasChecked: Bool { get }
    var isChecking: Bool { get }
    /// Looks for it again. A call during a check waits for that check.
    func check() async
}

extension ClaudeFinding {
    /// A check has run and found nothing.
    public var isMissing: Bool { hasChecked && path == nil }

    /// Looks only when no check has run yet, or the last one found nothing.
    public func checkIfMissing() async {
        guard path == nil else { return }
        await check()
    }
}
