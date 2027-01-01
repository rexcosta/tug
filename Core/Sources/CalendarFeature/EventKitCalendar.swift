import EventKit
import Shared
import SwiftUI

/// The Calendar app of this Mac. This is the only file that knows EventKit, and nothing in it saves, changes or deletes.
actor EventKitCalendar: MacCalendar {
    /// Made at the first reading, because one from before the access can stay empty. From then on it stays: macOS reports changes only while
    /// there is one.
    private var store: EKEventStore?
    /// Where macOS says that something changed.
    private let center: NotificationCenter

    init(center: NotificationCenter = .default) { self.center = center }

    nonisolated var access: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notAsked
        case .restricted: .restricted
        case .fullAccess: .full
        default: .refused
        }
    }

    func requestAccess() async {
        // The access tells what came of it.
        _ = try? await EKEventStore().requestFullAccessToEvents()
    }

    func read(_ range: Range<Date>) -> MacReading? {
        // With an access that may only add events, macOS would ask here.
        guard access == .full else {
            store = nil
            return nil
        }
        let store = store ?? EKEventStore()
        self.store = store
        let calendars = store.calendars(for: .event).map(MacCalendarInfo.init)
        let found = store.events(matching: store.predicateForEvents(withStart: range.lowerBound, end: range.upperBound, calendars: nil))
        let calendar = Calendar.gregorian(), events = found.compactMap { MacEvent($0, in: calendar) }
        // Without access, macOS gives nothing, and no error.
        return access == .full ? MacReading(calendars: calendars, events: events) : nil
    }

    func sync() {
        if access == .full { store?.refreshSourcesIfNecessary() }
    }

    nonisolated func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { [center] continuation in
            // At once: a task would begin to listen only later, and miss what comes before that.
            nonisolated(unsafe) let listener = center.addObserver(forName: .EKEventStoreChanged, object: nil, queue: nil) { _ in continuation.yield() }
            continuation.onTermination = { _ in center.removeObserver(listener) }
        }
    }
}

extension MacCalendarInfo {
    init(_ calendar: EKCalendar) {
        self.init(
            id: calendar.calendarIdentifier, name: calendar.title, account: calendar.source?.title ?? "",
            color: calendar.cgColor.map { Color(cgColor: $0) } ?? .gray
        )
    }
}

extension MacEvent {
    /// Nil when it is cancelled, or when the person declined it.
    init?(_ event: EKEvent, in calendar: Calendar) {
        let isDeclined = event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } == true
        guard event.status != .canceled, !isDeclined, let home = event.calendar, let start = event.startDate, let end = event.endDate else { return nil }
        // A day that moved alone has no rule of its own, but it is still one of the series.
        let repeats = event.hasRecurrenceRules || event.isDetached
        // A server can leave it empty.
        let external = event.calendarItemExternalIdentifier ?? ""
        self.init(
            id: external.isEmpty ? event.calendarItemIdentifier : external, calendar: MacCalendarInfo(home), title: event.title ?? "",
            time: EventTime(isAllDay: event.isAllDay, start: start, end: end, in: calendar),
            planned: (repeats ? event.occurrenceDate ?? start : start).inWholeSeconds, repeats: repeats, place: event.location, notes: event.notes ?? ""
        )
    }
}
