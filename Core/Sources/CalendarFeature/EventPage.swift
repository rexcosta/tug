import Shared
import SwiftUI

/// The right side: the selected event, or a reminder about something else. Or that nothing is selected.
struct EventPage: View {
    @Environment(CalendarStore.self) private var calendar
    let others: OtherFeatures

    var body: some View {
        switch calendar.selection.flatMap({ calendar.page(of: $0, in: others.reminders.all) }) {
        case .event(let event):
            // Another one starts at its own top.
            Page(title: event.title) { facts(of: event) } content: { content(of: event) }.id(event.id)
        case .reminder(let reminder):
            Page(title: reminder.subject.name(noteTitle: others.noteTitle)) {
                Fact(others.when(reminder, in: calendar.text)) { Image(systemName: "alarm") }
                Fact(reminder.detail(in: calendar.calendar)) { Image(systemName: "info.circle") }
            } content: {
                Button("Show") { others.show(reminder.subject) }.controlSize(.large)
            }
            .id(reminder.id)
        case nil:
            ContentUnavailableView("Nothing Selected", systemImage: "calendar", description: Text("Select an event or a reminder."))
        }
    }

    @ViewBuilder private func facts(of event: CalendarEvent) -> some View {
        Fact(calendar.text.when(event.time)) { Image(systemName: "clock") }
        Fact(event.home) { EventMark(calendar: event.calendar, size: 9) }
        if let place = event.place { Fact(place) { Image(systemName: "mappin.and.ellipse") } }
    }

    @ViewBuilder private func content(of event: CalendarEvent) -> some View {
        if let text = calendar.searchResult(for: event) { Label(text, systemImage: "calendar.badge.exclamationmark").foregroundStyle(.secondary) }
        if event.isFound {
            HStack(spacing: 10) {
                Menu {
                    RunActionItems(target: .event(event, in: calendar.calendar), actions: others.actions)
                } label: {
                    Label("Run Action", systemImage: "terminal")
                }
                .fixedSize()
                if let own = calendar.own(event) { OwnEventButtons(event: own, calendar: calendar) }
            }
            .controlSize(.large)
        }
        EventReminders(event: event, others: others)
        if !event.notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Notes").font(.headline)
                Text(event.notes).textSelection(.enabled)
            }
        }
    }
}

private struct Page<Facts: View, Content: View>: View {
    let title: String
    @ViewBuilder let facts: Facts
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.title2).bold()
                    VStack(alignment: .leading, spacing: 4) { facts }.foregroundStyle(.secondary)
                }
                .textSelection(.enabled)
                content
            }
            .padding(24)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct Fact<Icon: View>: View {
    let text: String
    let icon: Icon

    init(_ text: String, @ViewBuilder icon: () -> Icon) { (self.text, self.icon) = (text, icon()) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            icon.frame(width: 16).accessibilityHidden(true)
            Text(text)
        }
    }
}
