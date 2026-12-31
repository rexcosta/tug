import Shared
import SwiftUI

/// The selected event, or that there is none.
struct EventPage: View {
    @Environment(CalendarStore.self) private var calendar
    let reminders: any EventReminding

    var body: some View {
        if let event = calendar.selected ?? calendar.sought.flatMap({ CalendarEvent($0, in: calendar.calendar) }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header(of: event)
                    if let text = calendar.searchResult { Label(text, systemImage: "calendar.badge.exclamationmark").foregroundStyle(.secondary) }
                    if let own = calendar.own(event) {
                        HStack(spacing: 10) { OwnEventButtons(event: own, calendar: calendar) }.controlSize(.large)
                    }
                    EventReminders(event: event, reminders: reminders)
                    if !event.notes.isEmpty { notes(of: event) }
                }
                .padding(24)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Another event starts at its own top.
            .id(event.id)
        } else {
            ContentUnavailableView("Nothing Selected", systemImage: "calendar", description: Text("Select an event."))
        }
    }

    private func header(of event: CalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(event.title).font(.title2).bold()
            VStack(alignment: .leading, spacing: 4) {
                fact(calendar.text.when(event.time)) { Image(systemName: "clock") }
                fact(event.home) { EventMark(calendar: event.calendar, size: 9) }
                if let place = event.place { fact(place) { Image(systemName: "mappin.and.ellipse") } }
            }
            .foregroundStyle(.secondary)
        }
        .textSelection(.enabled)
    }

    private func fact(_ text: String, icon: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            icon().frame(width: 16).accessibilityHidden(true)
            Text(text)
        }
    }

    private func notes(of event: CalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes").font(.headline)
            Text(event.notes).textSelection(.enabled)
        }
    }
}
