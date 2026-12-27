import Shared
import SwiftUI

/// The News menu of the menu bar.
public struct NewsCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let news: NewsStore
    let actions: any ActionRunning

    public init(news: NewsStore, actions: any ActionRunning) {
        self.news = news
        self.actions = actions
    }

    public var body: some Commands {
        CommandMenu("News") {
            Button("Show News") { openWindow(id: NewsWindow.id) }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Button("Add Source…") {
                openWindow(id: NewsWindow.id)
                news.isAdding = true
            }
            MarkAllAsReadButton(news: news, selection: news.selection)
            Divider()
            Button("Choose Folder for Actions…") { Task { await actions.chooseFolder(for: .news) } }
        }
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
