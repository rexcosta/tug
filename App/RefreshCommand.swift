import CalendarFeature
import CleanupFeature
import ComputerFeature
import DashboardFeature
import EmulatorsFeature
import FirebaseFeature
import GitHubFeature
import JiraFeature
import NewsFeature
import SessionsFeature
import SwiftUI

/// Refresh in the View menu: GitHub, the news, the scan, the crashes, Jira, the calendar, the emulators, the computer or the sessions of Claude
/// Code when their window is in front, and the widgets of the dashboard otherwise.
struct RefreshCommand: View {
    /// Each of them comes only from its own window.
    @FocusedValue(GitHubStore.self) private var github
    @FocusedValue(NewsStore.self) private var news
    @FocusedValue(CleanupStore.self) private var cleanup
    @FocusedValue(FirebaseStore.self) private var firebase
    @FocusedValue(JiraStore.self) private var jira
    @FocusedValue(CalendarStore.self) private var calendar
    @FocusedValue(EmulatorStore.self) private var emulators
    @FocusedValue(ComputerStore.self) private var computer
    @FocusedValue(SessionStore.self) private var sessions
    let dashboard: DashboardStore

    var body: some View {
        Button("Refresh") {
            if let cleanup { return cleanup.scanAgain() }
            if let firebase { return firebase.refresh() }
            if let jira { return jira.refresh() }
            if let calendar { return calendar.refresh() }
            if let emulators { return emulators.refresh() }
            if let computer { return computer.refresh() }
            if let sessions { return sessions.refresh() }
            Task {
                if let github { return await github.refresh() }
                if let news { return await news.refresh() }
                await dashboard.refresh()
            }
        }
        .keyboardShortcut("r")
    }
}
