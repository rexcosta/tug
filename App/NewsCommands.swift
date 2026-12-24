import DashboardCore
import SwiftUI

/// The News menu of the menu bar.
struct NewsCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let news: NewsStore
    let runner: ActionRunner

    var body: some Commands {
        CommandMenu("News") {
            Button("Show News") { openWindow(id: "news") }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Button("Add Source…") {
                openWindow(id: "news")
                news.isAdding = true
            }
            MarkAllAsReadButton(news: news, selection: news.selection)
            Divider()
            Button("Choose Folder for Actions…") { Task { await runner.chooseFolder(for: .news) } }
        }
    }
}

/// Refresh in the View menu: the news or the scan when their window is in front, and GitHub otherwise.
struct RefreshCommand: View {
    /// Only the News window gives it, and only the Cleanup window gives the other.
    @FocusedValue(NewsStore.self) private var news
    @FocusedValue(CleanupStore.self) private var cleanup
    let dashboard: DashboardStore

    var body: some View {
        Button("Refresh") {
            if let cleanup { return cleanup.scanAgain() }
            Task {
                if let news { await news.refresh() } else { await dashboard.refresh() }
            }
        }
        .keyboardShortcut("r")
    }
}

/// Marks the items of a source, or of all, as read. The store is passed in, because the menu bar has no environment.
struct MarkAllAsReadButton: View {
    let news: NewsStore
    let selection: NewsStore.Selection

    var body: some View {
        Button("Mark All as Read") { news.markAllAsRead(in: selection) }
            .disabled(news.unreadCount(in: selection) == 0)
    }
}
