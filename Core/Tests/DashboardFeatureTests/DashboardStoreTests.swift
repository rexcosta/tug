import Shared
import Testing
import TestSupport
@testable import DashboardFeature

@MainActor @Suite(.timeLimit(.minutes(1))) struct DashboardStoreTests {
    private let clock = FakeClock(), feature = FakeFeature()

    private func makeStore(_ widgets: any DashboardWidget...) -> DashboardStore {
        DashboardStore(widgets: widgets, now: { [clock] in clock.now }, wait: { [clock] in await clock.wait($0) })
    }

    // MARK: By itself

    @Test func itReadsAWidgetAtOnceAndThenAtItsInterval() async {
        let store = makeStore(FakeWidget(feature: feature))
        #expect(feature.readings == 0)
        store.isVisible = true
        await until { clock.waiting == 1 }
        #expect(feature.readings == 1 && clock.waits == [.seconds(300)])
        clock.move(.seconds(300))
        await until { clock.waits.count == 2 }
        #expect(feature.readings == 2 && clock.waits == [.seconds(300), .seconds(300)])
        store.isVisible = false
    }

    /// Its feature reads by itself, or has everything in memory.
    @Test func aWidgetWithoutAnIntervalIsReadOnlyWhenThePersonAsks() async {
        let other = FakeFeature()
        let store = makeStore(FakeWidget(id: "quiet", refreshInterval: nil, feature: feature), FakeWidget(feature: other))
        store.isVisible = true
        await until { clock.waiting == 1 }
        #expect(feature.readings == 0 && other.readings == 1)
        await store.refresh()
        #expect(feature.readings == 1 && other.readings == 2)
        store.isVisible = false
    }

    /// Such as one that looks less often while its tool is missing.
    @Test func anIntervalThatChangesCountsFromTheNextPause() async {
        let store = makeStore(ChangingWidget(feature: feature))
        store.isVisible = true
        await until { clock.waiting == 1 }
        #expect(feature.readings == 1 && clock.waits == [.seconds(60)])
        clock.move(.seconds(60))
        await until { clock.waits.count == 2 }
        #expect(feature.readings == 2 && clock.waits == [.seconds(60), .seconds(5)])
        store.isVisible = false
    }

    @Test func whileNobodyCanSeeTheDashboardItReadsNothing() async {
        let store = makeStore(FakeWidget(feature: feature))
        store.isVisible = true
        await until { clock.waiting == 1 }
        store.isVisible = false
        await until { clock.waiting == 0 }
        clock.move(.seconds(3600))
        #expect(feature.readings == 1 && clock.waits.count == 1)
        // What shows is old by now.
        store.isVisible = true
        await until { clock.waiting == 1 }
        #expect(feature.readings == 2 && clock.waits.last == .seconds(300))
        store.isVisible = false
    }

    /// A window that covers the dashboard for a moment must not cost a reading each time.
    @Test func whoComesBackSoonSeesWhatWasRead() async {
        let store = makeStore(FakeWidget(feature: feature))
        store.isVisible = true
        await until { clock.waiting == 1 }
        clock.move(.seconds(100))
        store.isVisible = false
        await until { clock.waiting == 0 }
        store.isVisible = true
        await until { clock.waiting == 1 }
        #expect(feature.readings == 1 && clock.waits == [.seconds(300), .seconds(200)])
        store.isVisible = false
    }

    /// A Mac that just woke up often has no network yet. A widget that is read every hour must not say so for an hour.
    @Test func afterAFailureItTriesAgainInAMinute() async {
        let store = makeStore(FakeWidget(refreshInterval: .seconds(3600), feature: feature))
        feature.problem = "No network."
        store.isVisible = true
        await until { clock.waiting == 1 }
        #expect(clock.waits == [.seconds(60)])
        feature.problem = nil
        clock.move(.seconds(3600))
        await until { clock.waits.count == 2 }
        #expect(feature.readings == 2 && clock.waits == [.seconds(60), .seconds(3600)])
        store.isVisible = false
    }

    /// Some problems stay until the person does something, and each reading can start many processes.
    @Test func aWidgetThatKeepsFailingIsReadLessAndLess() async {
        let store = makeStore(FakeWidget(feature: feature))
        feature.problem = "Not allowed."
        store.isVisible = true
        for count in 1...4 {
            await until { clock.waits.count == count && clock.waiting == 1 }
            clock.move(.seconds(300))
        }
        await until { clock.waits.count == 5 }
        #expect(clock.waits == [60, 120, 240, 300, 300].map(Duration.seconds))
        feature.problem = nil
        await store.refresh()
        feature.problem = "No network."
        await store.refresh()
        clock.move(.seconds(300))
        await until { clock.waits.count == 6 }
        #expect(clock.waits.last == .seconds(120))
        store.isVisible = false
    }

    /// A tool that is stopped in the middle looks like one that failed.
    @Test func aReadingGoesOnWhenTheDashboardIsCovered() async {
        let gate = Gate()
        feature.whileReading = { await gate.pass() }
        let store = makeStore(FakeWidget(feature: feature))
        store.isVisible = true
        await gate.waitForArrival()
        store.isVisible = false
        store.isVisible = true
        await gate.open()
        await until { clock.waiting == 1 }
        #expect(feature.readings == 1 && feature.cancelled == 0 && clock.waits == [.seconds(300)])
        store.isVisible = false
    }

    // MARK: When the person asks

    @Test func aSecondRefreshWaitsForTheFirst() async {
        let gate = Gate()
        feature.whileReading = { await gate.pass() }
        let store = makeStore(FakeWidget(feature: feature))
        let first = Task { await store.refresh() }
        await gate.waitForArrival()
        #expect(store.isRefreshing && store.isRefreshing("fake") && !store.isRefreshing("another"))
        let second = Task { await store.refresh() }
        await gate.open()
        await first.value
        await second.value
        #expect(feature.readings == 1 && !store.isRefreshing && !store.isRefreshing("fake"))
    }

    /// The spinner of a quick one would only flicker, and so would the button in the toolbar.
    @Test func onlyAReadingThatTakesAWhileShows() async {
        let slow = FakeFeature(), gate = Gate(), slowGate = Gate()
        feature.whileReading = { await gate.pass() }
        slow.whileReading = { await slowGate.pass() }
        let store = makeStore(FakeWidget(id: "quick", isQuick: true, feature: feature), FakeWidget(feature: slow))
        let refresh = Task { await store.refresh() }
        await gate.waitForArrival()
        await slowGate.waitForArrival()
        #expect(store.isRefreshing && store.isRefreshing("fake") && !store.isRefreshing("quick"))
        await slowGate.open()
        await until { !store.isRefreshing("fake") }
        // The quick one still goes on.
        #expect(!store.isRefreshing && slow.readings == 1)
        await gate.open()
        await refresh.value
    }

    /// Or a widget would be read twice in a row.
    @Test func theIntervalStartsAgainAfterARefresh() async {
        let store = makeStore(FakeWidget(feature: feature))
        store.isVisible = true
        await until { clock.waiting == 1 }
        clock.move(.seconds(200))
        await store.refresh()
        #expect(feature.readings == 2)
        clock.move(.seconds(100))
        await until { clock.waits.count == 2 }
        #expect(feature.readings == 2 && clock.waits == [.seconds(300), .seconds(200)])
        store.isVisible = false
    }

    @Test func oneWidgetCanBeReadAlone() async {
        let other = FakeFeature()
        let store = makeStore(FakeWidget(feature: feature), FakeWidget(id: "other", feature: other))
        await store.refresh("other")
        #expect(feature.readings == 0 && other.readings == 1)
    }

    /// The person may just have installed the tool, or logged in, in Terminal.
    @Test func whenItComesToTheFrontItLooksAgainAtWhatNeedsASetup() async {
        let other = FakeFeature()
        feature.state = .needsTool("the GitHub CLI")
        let store = makeStore(FakeWidget(feature: feature), FakeWidget(id: "other", feature: other))
        store.cameToFront()
        await until { feature.readings == 1 && !store.isRefreshing }
        #expect(feature.readings == 1 && other.readings == 0)
        feature.state = .ready
        store.cameToFront()
        #expect(!store.isRefreshing)
    }
}
