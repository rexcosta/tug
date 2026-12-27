import DashboardCore
import SwiftUI

/// The menu bar's way to what is otherwise in context menus.
struct ReminderCommands: Commands {
    let dashboard: DashboardStore
    let reminders: any Reminding

    var body: some Commands {
        CommandMenu("Reminders") {
            Menu("Remind Me About This PR") {
                if let pr = dashboard.selectedPR { ReminderMenuItems(reminders: reminders, subject: ReminderSubject(pr)) }
            }
            .disabled(dashboard.selectedPR == nil)
            Menu("Remind Me About This Repository") {
                if let repository = dashboard.selectedRepository, let owner = dashboard.snapshot?.owner {
                    ReminderMenuItems(reminders: reminders, subject: ReminderSubject(repository, owner: owner))
                }
            }
            .disabled(dashboard.selectedRepository == nil)
        }
    }
}
