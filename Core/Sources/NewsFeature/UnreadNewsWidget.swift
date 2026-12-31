import Shared
import SwiftUI

/// "Did anything come out that I want to read?" The sources that have something unread, each with its newest item.
public struct UnreadNewsWidget: DashboardWidget {
    let news: NewsStore

    public init(news: NewsStore) { self.news = news }

    public var id: String { "news.unread" }
    public var title: String { "Unread News" }
    public var symbol: String { "newspaper" }
    public var windowID: String? { NewsWindow.id }

    public var state: WidgetState {
        if news.sources.isEmpty { return .needsSetup("Add a website to see its news here.", button: "Add Source…") }
        if !news.unreadBySource.isEmpty { return .ready }
        return news.knowsWhatIsUnread ? .empty("You have read everything.") : .loading
    }

    public var problem: String? {
        let failures = news.sources.compactMap { source in news.problem(of: source.id).map { (source: source.name, reason: $0) } }
        guard let first = failures.first else { return nil }
        if failures.count == 1 { return "\(first.source): \(first.reason)" }
        // Mostly the Mac has no connection.
        let isSameForAll = failures.allSatisfy { $0.reason == first.reason }
        return "\(failures.count) sources can’t be read\(isSameForAll ? ": \(first.reason)" : ".")"
    }

    public var content: some View { UnreadNews(news: news) }

    // No `refreshInterval`: the store reads by itself from the start of Tug on.
    public func refresh() async { await news.refresh() }
    /// The News window then opens with the sheet.
    public func setUp() { news.isAdding = true }
}

private struct UnreadNews: View {
    @Environment(\.widgetWindow) private var window
    let news: NewsStore

    var body: some View {
        // "5 min ago" stays right while the dashboard is open.
        TimelineView(.everyMinute) { time in
            WidgetRows(news.unreadBySource) { unread in
                WidgetRow {
                    news.selection = .source(unread.id)
                    window?.open()
                } label: {
                    UnreadRow(unread: unread, now: time.date)
                }
                .contextMenu { MarkAllAsReadButton(news: news, selection: .source(unread.id)) }
            }
        }
    }
}

private struct UnreadRow: View {
    let unread: NewsStore.Unread
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 8) {
                Text(unread.source.name)
                Spacer(minLength: 0)
                Text(unread.count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(unread.count) unread")
            }
            HStack(spacing: 4) {
                Text(unread.newest.title)
                // The title gives way, and not the time.
                if let date = unread.newest.date { Text("· \(ago(date, now: now))").fixedSize() }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .help(unread.newest.title)
    }
}
