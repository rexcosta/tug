import Shared
import SwiftUI

/// The repositories of an account on GitHub, their PRs, and the details of one of them.
public struct GitHubWindow: View {
    public static let id = "github"

    let store: GitHubStore
    let comments: CommentsStore
    let others: OtherFeatures

    public init(github: GitHubStore, comments: CommentsStore, reminders: any Reminding, actions: any ActionRunning) {
        store = github
        self.comments = comments
        others = OtherFeatures(reminders: reminders, actions: actions)
    }

    public var body: some View {
        Group {
            if let problem = store.setupProblem {
                SetupView(problem: problem)
            } else if store.account != nil {
                AccountView(others: others)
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
        .navigationTitle(store.selectedRepository?.name ?? "GitHub")
        .navigationSubtitle(store.snapshot.map { "Updated \(clockTime($0.fetchedAt))" } ?? "")
        // Tells ⌘R and the menus that this window is in front.
        .focusedSceneValue(store)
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

/// What the window and the widgets get from other features, for each of their repositories, PRs and comments.
struct OtherFeatures {
    let reminders: any Reminding
    let actions: any ActionRunning
}

private struct AccountView: View {
    @Environment(GitHubStore.self) private var store
    let others: OtherFeatures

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
        .notFoundAlert(store)
        .toolbar {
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
    @Environment(GitHubStore.self) private var store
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
