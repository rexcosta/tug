import Shared
import SwiftUI
import Testing
import TestSupport
@testable import NotesFeature

/// No reminders. It writes down what it is asked for, and what should have one.
final class NoReminders: Reminding {
    private(set) var asked: Set<ReminderSubject.ID> = []
    private(set) var wanted: [ReminderSubject] = []

    func upcoming(for id: ReminderSubject.ID) -> Reminder? { asked.insert(id); return nil }
    func unread(for id: ReminderSubject.ID) -> Reminder? { asked.insert(id); return nil }
    func set(_ subject: ReminderSubject, _ preset: ReminderPreset, replacing entry: Reminder.ID?) async { wanted.append(subject) }
    func customize(_ subject: ReminderSubject, replacing entry: Reminder.ID?) {}
    func remove(_ id: Reminder.ID) async {}
}

@MainActor @Suite struct NotesWindowTests {
    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async throws {
        let store = NoteStore(storage: MemoryStorage()), reminders = NoReminders()
        let note = store.add(text: "Release checklist")
        let file = try temporaryFolder().appending(path: "crash.txt")
        try write("x", to: file)
        await store.addAttachments([file], to: note.id)

        let window = draw(NotesWindow(notes: store, exporter: NoteExporter(), reminders: reminders))
        await until { !reminders.asked.isEmpty }
        #expect(reminders.asked == [ReminderSubject.id(ofNote: note.id)])
        withExtendedLifetime(window) {}
    }

    /// The person would miss one otherwise, and not know it.
    @Test func itSaysHowManyNotesTugCanNotRead() {
        let storage = MemoryStorage()
        func said() -> String? {
            let window = draw(NotesWindow(notes: NoteStore(storage: storage), exporter: NoteExporter(), reminders: NoReminders()))
            return spoken(in: window).first { $0.hasSuffix("can’t be read") }
        }
        #expect(said() == nil)
        storage.write(Data("{}".utf8), to: "Notes/\(UUID().uuidString)/note.json")
        #expect(said() == "1 note can’t be read")
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(NotesWindow.id == "notes") }
}
