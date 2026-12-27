import SwiftUI

/// The content of a Run Action menu: the actions of the target's kind.
public struct RunActionItems: View {
    let target: ActionTarget
    let actions: any ActionRunning

    public init(target: ActionTarget, actions: any ActionRunning) {
        self.target = target
        self.actions = actions
    }

    public var body: some View {
        let matching = actions.actions(of: target.kind)

        if matching.isEmpty {
            Button("New \(target.kind.title) Action…") { actions.newAction(of: target.kind) }
        } else {
            ForEach(matching) { action in
                Button(action.title) { Task { await actions.run(action, on: target) } }
            }
        }
    }
}
