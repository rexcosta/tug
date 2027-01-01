import Foundation
import Observation
import Shared

/// The news sources of the person, the items that their feeds have now, and which items are read. The items stay in memory. The
/// sources and the IDs of the read items are saved.
@MainActor @Observable
public final class NewsStore {
    /// What the list of sources has selected.
    enum Selection: Hashable, Sendable { case all, source(NewsSource.ID) }
    /// What came of an address, or of a feed that the person chose from several.
    enum Added: Equatable, Sendable { case source, choices([FoundFeed]), failed(String) }

    /// What `news.json` holds.
    private struct SourcesFile: Codable { var sources: SavedList<NewsSource> }

    /// What `news-read.json` holds. It changes much more often.
    private struct ReadFile: Codable {
        /// The IDs of the read items by the address of their feed: those that the feed has, and then those that left it, the last one first.
        var read: [String: [String]]
    }

    static let sourcesPath = "news.json"
    private static let readPath = "news-read.json"

    /// What Tug knows of a source since it started.
    private struct Content {
        /// The newest first.
        var items: [NewsItem] = []
        /// The IDs of those items that are unread.
        var unread: Set<String> = []
        var version: NewsClient.Version?
        /// Why the last reading failed. The items of the last good one stay.
        var problem: NewsError?
    }

    /// A source that has something unread.
    struct Unread: Identifiable {
        let source: NewsSource
        let count: Int
        let newest: NewsItem

        var id: NewsSource.ID { source.id }
    }

    private static let timeBetweenRefreshes: Duration = .seconds(30 * 60)
    private static let timeWithoutConnection: Duration = .seconds(60)
    /// An item can leave its feed and come back, as on the front page of Hacker News. It stays read for as long as its ID is among
    /// this many that left.
    private static let mostIDsThatLeft = 500

    /// From A to Z.
    private(set) var sources: [NewsSource] {
        get { savedSources.readable }
        set { savedSources.readable = newValue }
    }
    /// How many of the saved ones this Tug can't read. They don't show, and stay in the file for a newer Tug.
    var unreadableCount: Int { savedSources.unreadableCount }
    private var savedSources: SavedList<NewsSource>
    var selection = Selection.all
    /// Whether the sheet that adds a source is open. The menu bar opens it too.
    var isAdding = false

    private var contents: [NewsSource.ID: Content] = [:]
    private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var read: [String: [String]]

    @ObservationIgnored private let client: NewsClient
    @ObservationIgnored private let storage: any Storage

    /// The sources that this Mac has saved.
    public convenience init(storage: any Storage) { self.init(client: .live, storage: storage) }

    init(client: NewsClient, storage: any Storage) {
        self.client = client
        self.storage = storage
        savedSources = storage.load(SourcesFile.self, from: Self.sourcesPath)?.sources ?? SavedList()
        read = storage.load(ReadFile.self, from: Self.readPath)?.read ?? [:]
        // People can change the file, and an older Tug puts those that it can't read at the end.
        sources = Self.inOrder(sources)
    }

    // MARK: What shows

    /// The items of the selection, the newest first.
    var shown: [NewsItem] {
        switch selection {
        case .all: sources.flatMap { contents[$0.id]?.items ?? [] }.newestFirst
        case .source(let id): contents[id]?.items ?? []
        }
    }

    var isRefreshing: Bool { refreshTask != nil }

    /// Why the last reading of the source failed, for the person.
    func problem(of id: NewsSource.ID) -> String? { contents[id]?.problem?.message }

    func unreadCount(in selection: Selection) -> Int { ids(in: selection).reduce(0) { $0 + (contents[$1]?.unread.count ?? 0) } }

    func isUnread(_ id: NewsItem.ID) -> Bool { contents[id.feed]?.unread.contains(id.item) == true }

    /// The sources with the fewest unread items come first: a website that writes all day would hide the others.
    var unreadBySource: [Unread] {
        sources.compactMap { source in
            guard let content = contents[source.id], let newest = content.items.first(where: { content.unread.contains($0.id.item) }) else { return nil }
            return Unread(source: source, count: content.unread.count, newest: newest)
        }
        .sorted { ($0.count, $1.newest.date ?? .distantPast) < ($1.count, $0.newest.date ?? .distantPast) }
    }

    /// Whether all sources have answered since Tug started, and at least one of them with its items. Before that, nobody knows what is unread.
    var knowsWhatIsUnread: Bool {
        sources.allSatisfy { contents[$0.id] != nil } && sources.contains { contents[$0.id]?.version != nil }
    }

    private func ids(in selection: Selection) -> [NewsSource.ID] {
        switch selection {
        case .all: sources.map(\.id)
        case .source(let id): [id]
        }
    }

    // MARK: Read and unread

    /// Also for an item that left its feed, or that Tug hasn't read yet: a reminder about it can open it.
    func setRead(_ isRead: Bool, _ id: NewsItem.ID) {
        guard sources.contains(where: { $0.id == id.feed }) else { return }
        let others = readIDs(of: id.feed).filter { $0 != id.item }
        if isRead {
            contents[id.feed]?.unread.remove(id.item)
        } else if contents[id.feed]?.items.contains(where: { $0.id == id }) == true {
            contents[id.feed]?.unread.insert(id.item)
        }
        save(isRead ? [id.item] + others : others, of: id.feed)
    }

    func markAllAsRead(in selection: Selection) {
        for id in ids(in: selection) {
            guard let content = contents[id], !content.unread.isEmpty else { continue }
            contents[id]?.unread = []
            save(content.items.map(\.id.item).filter(content.unread.contains) + readIDs(of: id), of: id)
        }
    }

    private func readIDs(of id: NewsSource.ID) -> [String] { read[id.absoluteString] ?? [] }

    /// Nil when the source is gone.
    private func save(_ readIDs: [String]?, of id: NewsSource.ID) {
        guard readIDs != read[id.absoluteString] else { return }
        read[id.absoluteString] = readIDs
        storage.save(ReadFile(read: read), to: Self.readPath)
    }

    // MARK: Sources

    /// Adds the source at an address: a feed, or a website that announces one. All its items count as read, so that only what comes
    /// later is new. When the task is cancelled, nothing is added.
    func add(_ address: String) async -> Added {
        do throws(NewsError) { return add(try await client.find(address)) } catch { return .failed(error.message) }
    }

    /// Adds the feed that the person chose from several.
    func add(_ feed: FoundFeed) async -> Added {
        do throws(NewsError) {
            guard case .changed(let news, let version) = try await client.read(feed.url) else { throw .notAFeed }
            return add(.source(NewsSource(feed: feed.url, name: news.name), news, version))
        } catch { return .failed(error.message) }
    }

    private func add(_ found: NewsClient.Found) -> Added {
        // The person closed the sheet, so nobody sees the answer.
        guard !Task.isCancelled else { return .failed("") }

        switch found {
        case .choices(let feeds):
            return .choices(feeds)
        case .source(let source, let news, let version):
            if !sources.contains(where: { $0.id == source.id }) {
                contents[source.id] = Content(items: news.items, version: version)
                save(news.items.map(\.id.item), of: source.id)
                sources.append(source)
                saveSources()
            }
            selection = .source(source.id)
            return .source
        }
    }

    func remove(_ id: NewsSource.ID) {
        sources.removeAll { $0.id == id }
        contents[id] = nil
        save(nil, of: id)
        if selection == .source(id) { selection = .all }
        saveSources()
    }

    private func saveSources() {
        sources = Self.inOrder(sources)
        storage.save(SourcesFile(sources: savedSources), to: Self.sourcesPath)
    }

    private static func inOrder(_ sources: [NewsSource]) -> [NewsSource] {
        sources.sorted { a, b in
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.feed.absoluteString < b.feed.absoluteString : order == .orderedAscending
        }
    }

    // MARK: Refresh

    /// Reads all sources again. A call during a refresh waits for that one.
    public func refresh() async {
        if let refreshTask { return await refreshTask.value }
        let task = Task {
            await load()
            refreshTask = nil
        }
        refreshTask = task
        await task.value
    }

    /// Refreshes now and then every 30 minutes, until the task is cancelled. While there is no connection, it tries every minute: a Mac
    /// that just woke up often has none yet.
    public func keepFresh(wait: @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }) async {
        while !Task.isCancelled {
            await refresh()
            await wait(hasConnection ? Self.timeBetweenRefreshes : Self.timeWithoutConnection)
        }
    }

    /// False when no source at all could be reached.
    private var hasConnection: Bool {
        sources.isEmpty || sources.contains { source in
            let problem = contents[source.id]?.problem
            return problem != .offline && problem != .noWebsite
        }
    }

    /// Reads the sources at the same time, and takes each one as soon as it is there, so that a slow website holds up no other.
    private func load() async {
        await withTaskGroup(of: (NewsSource.ID, Result<NewsClient.Reading, NewsError>).self) { group in
            for source in sources {
                let version = contents[source.id]?.version
                group.addTask { [client] in
                    do throws(NewsError) {
                        return (source.id, .success(try await client.read(source.feed, since: version)))
                    } catch {
                        return (source.id, .failure(error))
                    }
                }
            }
            for await (id, result) in group { take(result, for: id) }
        }
    }

    private func take(_ result: Result<NewsClient.Reading, NewsError>, for id: NewsSource.ID) {
        // The person may have removed the source meanwhile.
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }

        switch result {
        case .failure(let problem):
            contents[id, default: Content()].problem = problem
        case .success(.changed(let news, let version)) where !news.items.isEmpty || contents[id]?.items.isEmpty != false:
            take(news, version, for: id)
            if sources[index].name != news.name {
                sources[index].name = news.name
                saveSources()
            }
        case .success:
            // Nothing new. A feed that is suddenly empty counts as that too: it is more likely a fault of the website than news.
            contents[id]?.problem = nil
        }
    }

    private func take(_ news: NewsFeed, _ version: NewsClient.Version, for id: NewsSource.ID) {
        let items = news.items.map(\.id.item)
        let current = Set(items), saved = readIDs(of: id), read = Set(saved)
        contents[id] = Content(items: news.items, unread: current.subtracting(read), version: version)
        save(items.filter(read.contains) + saved.filter { !current.contains($0) }.prefix(Self.mostIDsThatLeft), of: id)
    }
}
