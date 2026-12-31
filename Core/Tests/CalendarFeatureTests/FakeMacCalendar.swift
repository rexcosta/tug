import Foundation
import Shared
import TestSupport
@testable import CalendarFeature

extension MacCalendarInfo {
    static let work = MacCalendarInfo(id: "work-1", name: "Work", account: "Example Mail", color: .blue)
    static let home = MacCalendarInfo(id: "home-1", name: "Home", account: "iCloud", color: .green)
    static let holidays = MacCalendarInfo(id: "holidays-1", name: "Holidays", account: "Subscribed", color: .red)
}

/// The title is also its ID, unless it says otherwise.
func macEvent(
    _ title: String = "Team standup", _ time: EventTime = moments("2027-01-14T09:30:00Z", "2027-01-14T09:45:00Z"), in calendar: MacCalendarInfo = .work,
    id: String? = nil, planned: String? = nil, repeats: Bool = false, place: String? = nil, notes: String = ""
) -> MacEvent {
    MacEvent(
        id: id ?? title, calendar: calendar, title: title, time: time, planned: planned.map(at) ?? time.start(in: TestSupport.calendar()),
        repeats: repeats, place: place, notes: notes
    )
}

/// A Calendar app with made-up events. Like macOS, it gives nothing without access, and it says that something changed, but not what.
final class FakeMacCalendar: MacCalendar, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Range<Date>] = []
    private var refused = 0
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]

    var access = CalendarAccess.full
    /// What the person says when macOS asks.
    var answer = CalendarAccess.full
    var calendars: [MacCalendarInfo] = [.work, .home]
    var events: [MacEvent] = []
    /// Runs before each answer, so that a test can hold it. The answer has the events from before.
    var beforeAnswer: @Sendable () async -> Void = {}
    /// The access went away during a reading, and was back at its end.
    var isInterrupted = false
    private(set) var requests = 0
    private(set) var syncs = 0

    /// What Tug asked for.
    var reads: [Range<Date>] { lock.withLock { recorded } }
    /// How often it gave nothing, because Tug had no access.
    var refusals: Int { lock.withLock { refused } }
    var isFollowed: Bool { lock.withLock { !listeners.isEmpty } }

    func requestAccess() async {
        requests += 1
        access = answer
    }

    func read(_ range: Range<Date>) async -> MacReading? {
        guard access == .full else {
            lock.withLock { refused += 1 }
            return nil
        }
        lock.withLock { recorded.append(range) }
        let found = events.filter { event in
            let days = event.time.days(in: calendar())
            return days.lowerBound.start(in: calendar()) < range.upperBound && days.upperBound.adding(1).start(in: calendar()) > range.lowerBound
        }
        let reading = MacReading(calendars: calendars, events: found)
        await beforeAnswer()
        return access == .full && !isInterrupted ? reading : nil
    }

    func sync() async { syncs += 1 }

    /// Changes in a row are one, as long as nobody takes them.
    func changes() -> AsyncStream<Void> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            lock.withLock { listeners[id] = continuation }
            continuation.onTermination = { _ in self.lock.withLock { self.listeners[id] = nil } }
        }
    }

    /// As when something changes in the Calendar app.
    func change() { for listener in lock.withLock({ Array(listeners.values) }) { listener.yield() } }
}
