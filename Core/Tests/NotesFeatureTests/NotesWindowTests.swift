import Shared
import SwiftUI
import Testing
import TestSupport
@testable import NotesFeature

/// No reminders, and nowhere to set one.
private final class NoReminders: Reminding {
    private(set) var asked: Set<ReminderSubject.ID> = []

    func upcoming(for id: ReminderSubject.ID) -> Reminder? { asked.insert(id); return nil }
    func unread(for id: ReminderSubject.ID) -> Reminder? { asked.insert(id); return nil }
    func set(_ subject: ReminderSubject, _ preset: ReminderPreset, replacing entry: Reminder.ID?) async {}
    func customize(_ subject: ReminderSubject, replacing entry: Reminder.ID?) {}
    func remove(_ id: Reminder.ID) async {}
}

@MainActor @Suite struct NotesWindowTests {
    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async throws {
        let store = NoteStore(folder: try temporaryFolder()), reminders = NoReminders()
        let note = store.add(text: "Release checklist")
        let file = try temporaryFolder().appending(path: "crash.txt")
        try write("x", to: file)
        await store.addAttachments([file], to: note.id)

        let window = draw(NotesWindow(notes: store, exporter: NoteExporter(), reminders: reminders))
        await until { !reminders.asked.isEmpty }
        #expect(reminders.asked == [ReminderSubject.id(ofNote: note.id)])
        withExtendedLifetime(window) {}
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(NotesWindow.id == "notes") }
}
