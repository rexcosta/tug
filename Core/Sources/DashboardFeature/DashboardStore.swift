import Observation
import Shared

/// The widgets of the dashboard, and when to read each of them again.
@MainActor @Observable
public final class DashboardStore {
    /// In the order in which they show.
    let widgets: [any DashboardWidget]
    /// Whether someone can see the dashboard. While nobody can, it reads nothing by itself.
    var isVisible = false {
        didSet {
            guard isVisible != oldValue else { return }
            for loop in loops { loop.cancel() }
            loops = isVisible ? widgets.map { widget in Task { await keepFresh(widget) } } : []
        }
    }

    /// The IDs of the widgets that are being read, without the quick ones.
    private var refreshing: Set<String> = []
    /// All that go on now, by the ID of their widget.
    @ObservationIgnored private var readings: [String: Task<Void, Never>] = [:]
    /// When the last one ended, good or not.
    @ObservationIgnored private var ends: [String: ContinuousClock.Instant] = [:]
    /// How many have failed since the last good one.
    @ObservationIgnored private var failures: [String: Int] = [:]
    @ObservationIgnored private var loops: [Task<Void, Never>] = []
    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    @ObservationIgnored private let wait: @MainActor (Duration) async -> Void

    public convenience init(widgets: [any DashboardWidget]) {
        self.init(widgets: widgets, now: { .now }, wait: { try? await Task.sleep(for: $0) })
    }

    init(widgets: [any DashboardWidget], now: @escaping () -> ContinuousClock.Instant, wait: @escaping @MainActor (Duration) async -> Void) {
        assert(Set(widgets.map(\.id)).count == widgets.count, "Two widgets have the same ID")
        self.widgets = widgets
        self.now = now
        self.wait = wait
    }

    /// For the spinners.
    var isRefreshing: Bool { !refreshing.isEmpty }
    func isRefreshing(_ id: String) -> Bool { refreshing.contains(id) }

    /// For the person, who wants to see what is new now. It reads all widgets.
    public func refresh() async {
        for reading in widgets.map(read) { await reading.value }
    }

    func refresh(_ id: String) async {
        if let widget = widgets.first(where: { $0.id == id }) { await read(widget).value }
    }

    /// For when Tug or the dashboard comes to the front. The person may just have set up a tool, in Terminal or in another window.
    func cameToFront() {
        for widget in widgets { if case .needsSetup = widget.state { read(widget) } }
    }

    private func keepFresh(_ widget: any DashboardWidget) async {
        guard let interval = widget.refreshInterval else { return }
        while !Task.isCancelled {
            let rest = ends[widget.id].map { pause(after: failures[widget.id, default: 0], interval) - $0.duration(to: now()) } ?? .zero
            if rest > .zero { await wait(rest) } else { await read(widget).value }
        }
    }

    /// A Mac that just woke up often has no network yet, so the next try comes soon. When that fails too, each pause is twice as long as the one
    /// before: a reading can start many processes, and some problems stay until the person does something.
    private func pause(after failures: Int, _ interval: Duration) -> Duration {
        failures == 0 ? interval : min(interval, .seconds(60) * (1 << min(failures - 1, 10)))
    }

    /// Joins the reading that goes on, if there is one.
    @discardableResult private func read(_ widget: any DashboardWidget) -> Task<Void, Never> {
        if let reading = readings[widget.id] { return reading }
        // Not a part of the loop, which ends when someone covers the dashboard: a tool that is stopped in the middle looks like one that failed.
        let reading = Task {
            await widget.refresh()
            failures[widget.id] = widget.problem == nil ? 0 : failures[widget.id, default: 0] + 1
            ends[widget.id] = now()
            readings[widget.id] = nil
            if !widget.isQuick { refreshing.remove(widget.id) }
        }
        readings[widget.id] = reading
        if !widget.isQuick { refreshing.insert(widget.id) }
        return reading
    }
}
