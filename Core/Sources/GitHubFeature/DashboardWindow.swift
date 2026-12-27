import Shared
import SwiftUI

extension DashboardStore {
    /// macOS saves the size and the place of the main window under it. The window is generic, so it can't hold it.
    public static let windowID = "dashboard"
}

/// The main window: the repositories of an account, their PRs, and the details of one of them.
public struct DashboardWindow<Buttons: ToolbarContent>: View {
    let store: DashboardStore
    let comments: CommentsStore
    let others: OtherFeatures
    let buttons: Buttons

    /// `buttons` are those of the other features. They show once GitHub is set up, before the one that refreshes.
    public init(
        store: DashboardStore, comments: CommentsStore, reminders: any Reminding, actions: any ActionRunning,
        @ToolbarContentBuilder buttons: () -> Buttons
    ) {
        self.store = store
        self.comments = comments
        others = OtherFeatures(reminders: reminders, actions: actions)
        self.buttons = buttons()
    }

    public var body: some View {
        Group {
            if let problem = store.setupProblem {
                SetupView(problem: problem)
            } else if store.account != nil {
                DashboardView(others: others, buttons: buttons)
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
        .task { await store.keepFresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await store.recheckSetup() }
        }
        // gh would go on waiting for the code after the app has quit.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            store.cancelLogin()
        }
        // Last, so that the sheets have them too.
        .environment(store)
        .environment(comments)
    }
}

/// What the window gets from other features, for each of its repositories, PRs and comments.
struct OtherFeatures {
    let reminders: any Reminding
    let actions: any ActionRunning
}

private struct DashboardView<Buttons: ToolbarContent>: View {
    @Environment(DashboardStore.self) private var store
    let others: OtherFeatures
    let buttons: Buttons

    var body: some View {
        NavigationSplitView {
            SidebarView(others: others)
                .navigationSplitViewColumnWidth(min: 220, ideal: 270, max: 380)
        } content: {
            PRListView(others: others)
                .navigationSplitViewColumnWidth(min: 280, ideal: 360, max: 520)
        } detail: {
            Group {
                if let pr = store.selectedPR, let snapshot = store.snapshot {
                    PRDetailView(pr: pr, viewer: snapshot.viewer, now: snapshot.fetchedAt, others: others)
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
        .notFoundAlert(store)
        .toolbar {
            buttons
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
