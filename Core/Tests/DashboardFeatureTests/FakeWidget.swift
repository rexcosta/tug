import Observation
import Shared
import SwiftUI
@testable import DashboardFeature

/// Stands in for a feature: a test says what its widget has to show, and it writes down what the widget is asked for.
@MainActor @Observable final class FakeFeature {
    var state = WidgetState.ready
    var problem: String?
    var readAt: Date?
    @ObservationIgnored var whileReading: () async -> Void = {}
    @ObservationIgnored private(set) var readings = 0
    /// Those that were cancelled in the middle.
    @ObservationIgnored private(set) var cancelled = 0
    @ObservationIgnored var setUps = 0
    @ObservationIgnored var drawings = 0

    func read() async {
        readings += 1
        await whileReading()
        if Task.isCancelled { cancelled += 1 }
    }
}

struct FakeWidget: DashboardWidget {
    var id = "fake"
    var title = "Fake Widget"
    var windowID: String? = "fake"
    var refreshInterval: Duration? = .seconds(300)
    var isQuick = false
    let feature: FakeFeature

    var symbol: String { "star" }
    var state: WidgetState { feature.state }
    var problem: String? { feature.problem }
    var readAt: Date? { feature.readAt }
    var content: some View { FakeRows(feature: feature) }
    func refresh() async { await feature.read() }
    func setUp() { feature.setUps += 1 }
}

/// Looks every minute until its second reading, and then every 5 seconds.
struct ChangingWidget: DashboardWidget {
    let feature: FakeFeature

    var id: String { "changing" }
    var title: String { "Changing Widget" }
    var symbol: String { "star" }
    var windowID: String? { nil }
    var state: WidgetState { feature.state }
    var content: some View { FakeRows(feature: feature) }
    var refreshInterval: Duration? { feature.readings < 2 ? .seconds(60) : .seconds(5) }
    func refresh() async { await feature.read() }
}

private struct FakeRows: View {
    let feature: FakeFeature

    var body: some View {
        feature.drawings += 1
        return Text("A row")
    }
}

/// Stands still until a test moves it.
@MainActor final class FakeClock {
    private(set) var now = ContinuousClock.now
    /// How long the dashboard wanted to wait, each time.
    private(set) var waits: [Duration] = []
    private(set) var waiting = 0

    func wait(_ duration: Duration) async {
        waits.append(duration)
        waiting += 1
        let end = now + duration
        while now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(1)) }
        waiting -= 1
    }

    func move(_ duration: Duration) { now += duration }
}
