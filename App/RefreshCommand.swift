import CalendarFeature
import CleanupFeature
import EmulatorsFeature
import FirebaseFeature
import GitHubFeature
import JiraFeature
import NewsFeature
import SwiftUI

/// Refresh in the View menu: the news, the scan, the crashes, Jira, the calendar or the emulators when their window is in front, and
/// GitHub otherwise.
struct RefreshCommand: View {
    /// Each of them comes only from its own window.
    @FocusedValue(NewsStore.self) private var news
    @FocusedValue(CleanupStore.self) private var cleanup
    @FocusedValue(FirebaseStore.self) private var firebase
    @FocusedValue(JiraStore.self) private var jira
    @FocusedValue(CalendarStore.self) private var calendar
    @FocusedValue(EmulatorStore.self) private var emulators
    let dashboard: DashboardStore

    var body: some View {
        Button("Refresh") {
            if let cleanup { return cleanup.scanAgain() }
            if let firebase { return firebase.refresh() }
            if let jira { return jira.refresh() }
            if let calendar { return calendar.refresh() }
            if let emulators { return emulators.refresh() }
            Task {
                if let news { await news.refresh() } else { await dashboard.refresh() }
            }
        }
        .keyboardShortcut("r")
    }
}
