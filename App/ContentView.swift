import ActionsFeature
import CleanupFeature
import DashboardCore
import EmulatorsFeature
import FirebaseFeature
import JiraFeature
import NewsFeature
import NotesFeature
import RemindersFeature
import SwiftUI

struct ContentView: View {
    @Environment(DashboardStore.self) private var store
    @Environment(ReminderStore.self) private var reminders
    /// Only the app knows what a click on a reminder opens.
    let remindersButton: RemindersButton

    var body: some View {
        Group {
            if let problem = store.setupProblem {
                SetupView(problem: problem)
            } else if store.account != nil {
                DashboardView(remindersButton: remindersButton)
            } else if let error = store.refreshError {
                ContentUnavailableView {
                    Label("Can’t read GitHub", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    RetryButton(title: "Try Again").buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView("Reading GitHub…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Lets a click on a notification open a window, also one that waited for this window.
        .attachesWindowOpener()
        .task { await store.keepFresh() }
        .task { await reminders.keepSynced() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await store.recheckSetup() }
            Task { await reminders.sync() }
        }
        // gh would go on waiting for the code after the app has quit.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            store.cancelLogin()
        }
    }
}

private struct DashboardView: View {
    @Environment(DashboardStore.self) private var store
    @Environment(ReminderStore.self) private var reminders
    @Environment(ActionRunner.self) private var runner
    @Environment(NewsStore.self) private var news
    @Environment(EmulatorStore.self) private var emulators
    @Environment(\.openWindow) private var openWindow
    let remindersButton: RemindersButton

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 270, max: 380)
        } content: {
            PRListView()
                .navigationSplitViewColumnWidth(min: 280, ideal: 360, max: 520)
        } detail: {
            Group {
                if let pr = store.selectedPR, let snapshot = store.snapshot {
                    PRDetailView(pr: pr, viewer: snapshot.viewer, now: snapshot.fetchedAt)
                        .id(pr.id)
                } else if store.selectedRepository?.prs.isEmpty == false {
                    ContentUnavailableView("No PR selected", systemImage: "arrow.triangle.pull")
                } else {
                    // The list beside it already says there is nothing to show.
                    Color.clear
                }
            }
            .navigationSplitViewColumnWidth(min: 360, ideal: 540)
        }
        .navigationTitle(store.selectedRepository?.name ?? "Tug")
        .navigationSubtitle(store.snapshot.map { "Updated \(clockTime($0.fetchedAt))" } ?? "")
        .reminderDialogs(reminders, for: .dashboard)
        .notFoundAlert(store)
        .actionDialogs(runner, for: .dashboard)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { NewsButton(news: news) }
            ToolbarItem(placement: .primaryAction) {
                Button { openWindow(id: NotesWindow.id) } label: {
                    Label("Notes", systemImage: "note.text")
                }
                .help("Notes (⇧⌘N)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { openWindow(id: CleanupWindow.id) } label: {
                    Label("Cleanup", systemImage: "internaldrive")
                }
                .help("Cleanup (⇧⌘K)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { openWindow(id: FirebaseWindow.id) } label: {
                    Label("Firebase", systemImage: "flame")
                }
                .help("Firebase (⇧⌘F)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { openWindow(id: JiraWindow.id) } label: {
                    Label("Jira", systemImage: "checklist")
                }
                .help("Jira (⇧⌘J)")
            }
            ToolbarItem(placement: .primaryAction) { EmulatorsButton(emulators: emulators) }
            ToolbarItem(placement: .primaryAction) {
                Button { openWindow(id: ActionsWindow.id) } label: {
                    Label("Actions", systemImage: "terminal")
                }
                .help("Actions (⇧⌘A)")
            }
            ToolbarItem(placement: .primaryAction) { remindersButton }
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await store.refresh() } } label: {
                    if store.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(store.isRefreshing)
                .help("Refresh (⌘R). The data also refreshes every 5 minutes.")
            }
        }
    }
}

struct RetryButton: View {
    @Environment(DashboardStore.self) private var store
    let title: String

    var body: some View {
        Button { Task { await store.refresh() } } label: {
            if store.isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                Text(title)
            }
        }
        .disabled(store.isRefreshing)
    }
}
