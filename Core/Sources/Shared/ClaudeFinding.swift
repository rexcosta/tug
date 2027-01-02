import Observation

/// What a window needs to know about the `claude` command of Claude Code.
@MainActor public protocol ClaudeFinding: AnyObject, Observable {
    /// Where it is. Nil until a check has found it.
    var path: String? { get }
    var hasChecked: Bool { get }
    var isChecking: Bool { get }
    /// Looks for it again, also with the person's login shell, which can take seconds to start. A call during a check waits for that check.
    func check() async
    /// Looks only where it was, and in the folders that installers use. That takes no time, so a window can do it again and again. False when it
    /// isn't there. Then `path` stays as it is, because an update takes `claude` away for a moment.
    @discardableResult func checkFolders() -> Bool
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
