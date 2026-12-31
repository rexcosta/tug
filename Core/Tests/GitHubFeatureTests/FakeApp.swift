import Foundation
import Shared

/// Stands in for reminders and actions, and writes down what it is asked for.
final class FakeApp: Reminding, ActionRunning {
    private(set) var marks: Set<ReminderSubject.ID> = []

    func upcoming(for id: ReminderSubject.ID) -> Reminder? { marks.insert(id); return nil }
    func unread(for id: ReminderSubject.ID) -> Reminder? { marks.insert(id); return nil }
    func set(_ subject: ReminderSubject, _ preset: ReminderPreset, replacing entry: Reminder.ID?) async {}
    func customize(_ subject: ReminderSubject, replacing entry: Reminder.ID?) {}
    func remove(_ id: Reminder.ID) async {}
    func actions(of kind: Action.Kind) -> [Action] { [] }
    func run(_ action: Action, on target: ActionTarget) async {}
    func newAction(of kind: Action.Kind) {}
    func chooseFolder(for place: ActionFolder) async -> URL? { nil }
}
