import DashboardCore
import SwiftUI

struct ContentView: View {
    @Environment(DashboardStore.self) private var store
    @Environment(ReminderStore.self) private var reminders

    var body: some View {
        Group {
            if let problem = store.setupProblem {
                SetupView(problem: problem)
            } else if store.account != nil {
                DashboardView()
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
    @Environment(\.openWindow) private var openWindow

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
            ToolbarItem(placement: .primaryAction) { NewsButton() }
            ToolbarItem(placement: .primaryAction) {
                Button { openWindow(id: "notes") } label: {
                    Label("Notes", systemImage: "note.text")
                }
                .help("Notes (⇧⌘N)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { openWindow(id: "cleanup") } label: {
                    Label("Cleanup", systemImage: "internaldrive")
                }
                .help("Cleanup (⇧⌘K)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { openWindow(id: "firebase") } label: {
                    Label("Firebase", systemImage: "flame")
                }
                .help("Firebase (⇧⌘F)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { openWindow(id: "jira") } label: {
                    Label("Jira", systemImage: "checklist")
                }
                .help("Jira (⇧⌘J)")
            }
            ToolbarItem(placement: .primaryAction) { EmulatorsButton() }
            ToolbarItem(placement: .primaryAction) {
                Button { openWindow(id: "actions") } label: {
                    Label("Actions", systemImage: "terminal")
                }
                .help("Actions (⇧⌘A)")
            }
            ToolbarItem(placement: .primaryAction) { RemindersButton() }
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

extension View {
    /// A color that gives way to the selection's own text color, where a colored text
    /// on the accent color could not be read.
    func rowColor(_ style: some ShapeStyle) -> some View {
        modifier(RowColor(style: style))
    }
}

private struct RowColor<Style: ShapeStyle>: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence
    let style: Style

    func body(content: Content) -> some View {
        content.foregroundStyle(prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(style))
    }
}

func clockTime(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}
