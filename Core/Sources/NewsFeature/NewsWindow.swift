import AppKit
import Shared
import SwiftUI

/// The news of the person: their sources, and the items of the selected one.
public struct NewsWindow: View {
    public static let id = "news"

    let news: NewsStore
    let reminders: any Reminding
    let notes: any NoteTaking
    let actions: any ActionRunning

    public init(news: NewsStore, reminders: any Reminding, notes: any NoteTaking, actions: any ActionRunning) {
        self.news = news
        self.reminders = reminders
        self.notes = notes
        self.actions = actions
    }

    public var body: some View {
        @Bindable var news = news

        NavigationSplitView {
            SourceList()
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 340)
        } detail: {
            NewsList(reminders: reminders, notes: notes, actions: actions)
        }
        // Tells ⌘R that this window is in front.
        .focusedSceneValue(news)
        .sheet(isPresented: $news.isAdding) { AddSourceSheet() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await news.refresh() } } label: {
                    if news.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(news.isRefreshing || news.sources.isEmpty)
                .help("Refresh (⌘R). Tug also reads your sources every 30 minutes.")
            }
        }
        // Last, so that the sheet has it too.
        .environment(news)
    }
}

// MARK: - Sources

private struct SourceList: View {
    @Environment(NewsStore.self) private var news
    /// The source the person is asked about before it is removed.
    @State private var removing: NewsSource?

    var body: some View {
        @Bindable var news = news

        List(selection: $news.selection) {
            Label("All News", systemImage: "newspaper")
                .badge(news.unreadCount(in: .all))
                .contextMenu { MarkAllAsReadButton(news: news, selection: .all) }
                .tag(NewsStore.Selection.all)
            if !news.sources.isEmpty {
                Section("Sources") {
                    ForEach(news.sources) { source in
                        SourceRow(source: source)
                            .contextMenu {
                                MarkAllAsReadButton(news: news, selection: .source(source.id))
                                Button("Remove…", role: .destructive) { removing = source }
                            }
                            .tag(NewsStore.Selection.source(source.id))
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                UnreadableLine(news.unreadableCount, "source", in: NewsStore.sourcesPath)
                HStack(spacing: 4) {
                    Button { news.isAdding = true } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("Add a source")
                    .accessibilityLabel("Add Source")
                    Button { removing = selected } label: {
                        Image(systemName: "minus")
                    }
                    .buttonStyle(.borderless)
                    .disabled(selected == nil)
                    .help("Remove the selected source")
                    .accessibilityLabel("Remove Source")
                    Spacer()
                }
            }
            .padding(8)
        }
        .confirmationDialog(
            "Remove “\(removing?.name ?? "")”?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
        ) { source in
            Button("Remove", role: .destructive) { news.remove(source.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The reminders and notes that you made from its items stay.")
        }
    }

    private var selected: NewsSource? { news.sources.first { news.selection == .source($0.id) } }
}

private struct SourceRow: View {
    @Environment(NewsStore.self) private var news
    let source: NewsSource

    var body: some View {
        HStack(spacing: 6) {
            Text(source.name)
                .lineLimit(1)
                .help("\(source.name)\n\(source.feed.absoluteString)")
            if let problem = news.problem(of: source.id) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help(problem)
                    .accessibilityLabel(problem)
            }
        }
        .badge(news.unreadCount(in: .source(source.id)))
    }
}

// MARK: - Items

/// The items of the selection, or why there are none.
private struct NewsList: View {
    @Environment(NewsStore.self) private var news
    let reminders: any Reminding
    let notes: any NoteTaking
    let actions: any ActionRunning

    var body: some View {
        let items = news.shown

        if !items.isEmpty {
            // "5 min ago" stays right while the window is open.
            TimelineView(.everyMinute) { time in
                List(items) { NewsRow(item: $0, now: time.date, reminders: reminders, notes: notes, actions: actions) }
            }
            // Another selection starts at its top.
            .id(news.selection)
        } else if news.sources.isEmpty {
            ContentUnavailableView("No Sources", systemImage: "newspaper", description: Text("Click + to add a website."))
        } else if news.isRefreshing {
            ProgressView("Reading your news…")
        } else if let problem {
            ContentUnavailableView("Can’t Read the News", systemImage: "wifi.exclamationmark", description: Text(problem))
        } else {
            ContentUnavailableView("No Items", systemImage: "newspaper")
        }
    }

    /// Of the selected source, or of the first one that has any.
    private var problem: String? {
        switch news.selection {
        case .all: news.sources.lazy.compactMap { news.problem(of: $0.id) }.first
        case .source(let id): news.problem(of: id)
        }
    }
}

/// An item. A click opens its page, so the rows are buttons and none is ever selected.
private struct NewsRow: View {
    @Environment(NewsStore.self) private var news
    let item: NewsItem
    let now: Date
    let reminders: any Reminding
    let notes: any NoteTaking
    let actions: any ActionRunning

    private var isUnread: Bool { news.isUnread(item.id) }

    var body: some View {
        Button { news.open(item.page, of: item.id) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(.tint)
                    .frame(width: 8, height: 8)
                    .opacity(isUnread ? 1 : 0)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).lineLimit(2)
                    Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(item.page.absoluteString)
                ReminderMark(reminders: reminders, id: ReminderSubject.id(ofNews: item.id))
            }
            .padding(.vertical, 2)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isUnread ? "Unread" : "")
        .contextMenu { NewsItemMenu(item: item, news: news, reminders: reminders, notes: notes, actions: actions) }
    }

    private var detail: String { item.date.map { "\(item.source) · \(ago($0, now: now))" } ?? item.source }
}

/// The context menu of an item.
struct NewsItemMenu: View {
    let item: NewsItem
    let news: NewsStore
    let reminders: any Reminding
    let notes: any NoteTaking
    let actions: any ActionRunning

    private var isUnread: Bool { news.isUnread(item.id) }

    var body: some View {
        Button("Open in Browser") { news.open(item.page, of: item.id) }
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.page.absoluteString, forType: .string)
        }
        Divider()
        Button(isUnread ? "Mark as Read" : "Mark as Unread") { news.setRead(isUnread, item.id) }
        Divider()
        Menu("Remind Me") { ReminderMenuItems(reminders: reminders, subject: ReminderSubject(item)) }
        Button("Make a Note") { notes.makeNote(text: item.noteText, files: []) }
        Menu("Run Action") { RunActionItems(target: .news(item), actions: actions) }
    }
}

extension NewsStore {
    /// The same for the item of a reminder, which may have left its feed.
    public func open(_ page: URL, of item: ReminderSubject.News) { open(page, of: item.id) }

    /// Opens the page of an item in the browser. The item then counts as read.
    func open(_ page: URL, of id: NewsItem.ID) {
        NSWorkspace.shared.open(page)
        setRead(true, id)
    }
}

// MARK: - The main window

/// News in the toolbar of the main window, with the number of unread items.
public struct NewsButton: View {
    @Environment(\.openWindow) private var openWindow
    let news: NewsStore

    public init(news: NewsStore) { self.news = news }

    public var body: some View {
        let unread = news.unreadCount(in: .all)

        Button { openWindow(id: NewsWindow.id) } label: {
            HStack(spacing: 3) {
                Image(systemName: "newspaper")
                if unread > 0 { Text(unread, format: .number).monospacedDigit().fontWeight(.semibold) }
            }
        }
        .help("News (⌥⌘N)")
        .accessibilityLabel(unread > 0 ? "News, \(unread) unread" : "News")
    }
}
