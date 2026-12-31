import Shared
import SwiftUI

/// Makes an event that is only in Tug, or changes one.
struct EventSheet: View {
    @Environment(CalendarStore.self) private var calendar
    @Environment(\.dismiss) private var dismiss
    @State private var draft: EventDraft
    @State private var inserter = PromptInserter()

    init(draft: EventDraft) { _draft = State(initialValue: draft) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(draft.isNew ? "New Event" : "Edit Event").font(.headline)
            Form {
                TextField("Title", text: $draft.title, prompt: Text(CalendarEvent.noTitle))
                Toggle("All day", isOn: $draft.isAllDay)
                DatePicker("Starts", selection: $draft.start, displayedComponents: parts)
                DatePicker("Ends", selection: $draft.end, displayedComponents: parts)
                LabeledContent("Notes") { PromptEditor(text: $draft.notes, inserter: inserter).frame(height: 90) }
            }
            // The fields show the days of the window, also for someone whose Mac has another calendar.
            .environment(\.calendar, calendar.calendar)
            .environment(\.timeZone, calendar.calendar.timeZone)
            HStack {
                Text("Only in Tug. It never shows in Calendar.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(draft.isNew ? "Create" : "Save") {
                    calendar.save(draft.event)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private var parts: DatePickerComponents { draft.isAllDay ? .date : [.date, .hourAndMinute] }
}

/// For an event that is only in Tug: on the right side, and in the menu of its row.
struct OwnEventButtons: View {
    let event: OwnEvent
    let calendar: CalendarStore

    var body: some View {
        Button { calendar.edit(event) } label: { Label("Edit…", systemImage: "pencil") }
        Button { calendar.deleting = event } label: { Label("Delete…", systemImage: "trash") }
    }
}
