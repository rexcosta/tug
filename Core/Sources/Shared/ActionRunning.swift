import Foundation

/// What a window needs to run the person's actions on its items.
@MainActor public protocol ActionRunning: AnyObject {
    /// In the order of the Actions window.
    func actions(of kind: Action.Kind) -> [Action]
    func run(_ action: Action, on target: ActionTarget) async
    /// Makes an action of this kind, and shows it in the Actions window.
    func newAction(of kind: Action.Kind)
    /// Asks where Terminal opens for this. Nil when the person cancels.
    @discardableResult func chooseFolder(for place: ActionFolder) async -> URL?
}
