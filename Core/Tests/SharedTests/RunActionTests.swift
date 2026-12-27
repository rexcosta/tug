import Foundation
import SwiftUI
import Testing
import TestSupport
@testable import Shared

/// Writes down what a Run Action menu asks for.
private final class FakeActions: ActionRunning {
    var all: [Action] = []
    private(set) var asked: [String] = []

    func actions(of kind: Action.Kind) -> [Action] { all.filter { $0.kind == kind } }
    func run(_ action: Action, on target: ActionTarget) async { asked.append("run \(action.name) on \(target.kind)") }
    func newAction(of kind: Action.Kind) { asked.append("new \(kind)") }
    func chooseFolder(for place: ActionFolder) async -> URL? { nil }
}

@MainActor @Suite struct RunActionTests {
    private let actions = FakeActions()
    private var window: NSWindow {
        draw(VStack { RunActionItems(target: ActionTarget(kind: .news, folder: .news) { _ in [:] }, actions: actions) })
    }

    @Test func aClickRunsTheActionOnTheTarget() async {
        actions.all = [Action(name: "Sum Up", kind: .news, prompt: ""), Action(name: "Review", kind: .branch, prompt: "")]
        #expect(press("Sum Up", in: window) && !press("Review", in: window) && !press("New News Action…", in: window))
        await until { !actions.asked.isEmpty }
        #expect(actions.asked == ["run Sum Up on news"])
    }

    @Test func withoutAnActionOfTheKindItOffersToMakeOne() {
        actions.all = [Action(name: "Review", kind: .branch, prompt: "")]
        #expect(press("New News Action…", in: window))
        #expect(actions.asked == ["new news"])
    }
}
