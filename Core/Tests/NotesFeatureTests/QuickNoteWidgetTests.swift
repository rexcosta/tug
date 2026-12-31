import AppKit
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import NotesFeature

@MainActor @Suite(.timeLimit(.minutes(1))) struct QuickNoteWidgetTests {
    private final class Opened { var windows: [String] = [] }
    private final class Clock { var now = Date.now.addingTimeInterval(-3.5 * 3600) }
    private let opened = Opened(), clock = Clock(), reminders = NoReminders()
    private let store: NoteStore, widget: QuickNoteWidget

    init() {
        store = NoteStore(storage: MemoryStorage(), now: { [clock] in clock.now })
        widget = QuickNoteWidget(notes: store, reminders: reminders)
    }

    /// In a place like that in the card.
    private func draw() -> NSWindow {
        let window = WidgetWindow(id: NotesWindow.id) { [opened] in opened.windows.append($0) }
        let content = widget.content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).environment(\.widgetWindow, window)
        return TestSupport.draw(content, size: NSSize(width: 312, height: 226))
    }
    private func field(in window: NSWindow) throws -> NSTextView { try #require(views(NSTextView.self, in: window.contentView).first) }
    private func type(_ text: String, in field: NSTextView) { field.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }

    /// All notes are in memory from the start of Tug on, and the field needs none.
    @Test func itIsAlwaysReady() {
        #expect(widget.state == .ready && widget.problem == nil && widget.refreshInterval == nil && widget.windowID == NotesWindow.id)
    }

    /// What the person arranges will be saved under it.
    @Test func itsIDStays() { #expect(widget.id == "notes.quick") }

    // MARK: The field

    private enum Way: CaseIterable { case button, commandReturn }

    /// False when there is nothing to save.
    private func save(_ way: Way, in window: NSWindow) -> Bool {
        way == .button ? press("Save Note", in: window) : window.performKeyEquivalent(with: returnKey(.command, in: window))
    }

    private func returnKey(_ modifiers: NSEvent.ModifierFlags, in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        )!
    }

    @Test(arguments: Way.allCases) private func theTextBecomesANoteAndLeavesTheField(way: Way) async throws {
        let window = draw(), field = try field(in: window)
        type("Call the bank\nabout the card", in: field)
        await until { save(way, in: window) }
        #expect(store.notes.map(\.text) == ["Call the bank\nabout the card"])
        await until { field.string.isEmpty }
        #expect(field.string.isEmpty && !save(way, in: window) && store.notes.count == 1)
    }

    @Test(arguments: Way.allCases) private func spacesCanNotBeSaved(way: Way) {
        store.quickNote = " \n"
        let window = draw()
        #expect(has(.button, in: window) && !save(way, in: window) && store.quickNote == " \n" && store.notes.isEmpty)
    }

    /// A note has several lines. The first one is its title.
    @Test func returnOnlyMakesANewLine() throws {
        store.quickNote = "Call the bank"
        let window = draw(), field = try field(in: window), key = returnKey([], in: window)
        #expect(!window.performKeyEquivalent(with: key))
        field.interpretKeyEvents([key])
        #expect(store.quickNote == "Call the bank\n" && store.notes.isEmpty)
    }

    /// The person can close the dashboard in the middle of a sentence.
    @Test func theTextIsStillThereWhenTheDashboardOpensAgain() throws {
        type("Call the", in: try field(in: draw()))
        #expect(try field(in: draw()).string == "Call the")
    }

    /// What is saved is what the person sees.
    @Test func anUndoCountsToo() throws {
        let window = draw(), field = try field(in: window)
        type("Call the bank", in: field)
        #expect(store.quickNote == "Call the bank")
        window.undoManager?.undo()
        #expect(field.string.isEmpty && store.quickNote.isEmpty)
    }

    /// ⌘Z would look for the text in a field that is empty, and throw an exception.
    @Test func aSavedNoteCanNotBeUndone() async throws {
        let window = draw(), field = try field(in: window)
        type("Call the bank", in: field)
        await until { press("Save Note", in: window) }
        await until { field.string.isEmpty }
        #expect(window.undoManager?.canUndo == false)
        type("Buy milk", in: field)
        #expect(window.undoManager?.canUndo == true)
    }

    /// macOS gives the cursor to the first field of a window that opens. Nobody can see this one.
    @Test func theCursorIsNowhereWhenTheDashboardOpens() throws {
        let window = draw(), field = try field(in: window)
        window.alphaValue = 0
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        #expect(window.firstResponder === window)
        #expect(window.makeFirstResponder(field) && window.firstResponder === field)
    }

    @Test func voiceOverSaysWhatTheFieldIs() throws { #expect(try field(in: draw()).accessibilityLabel() == "Quick Note") }

    @Test func aClickOnThePlaceholderIsOneOnTheField() throws {
        let window = draw(), field = try field(in: window), view = try #require(window.contentView)
        #expect(view.hitTest(field.convert(NSPoint(x: 20, y: 14), to: view.superview)) === field)
    }

    /// A line break is no text yet, but the cursor is on the second line then.
    @Test func thePlaceholderIsGoneWithTheFirstKey() async throws {
        let window = draw(), field = try field(in: window), before = picture(of: window)
        type("\n", in: field)
        await until { picture(of: window) != before }
        #expect(picture(of: window) != before)
    }

    private func picture(of window: NSWindow) -> Data? {
        guard let view = window.contentView, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: picture)
        return picture.tiffRepresentation
    }

    // MARK: The notes

    /// Also those that the search in the Notes window hides, but not a new one that is still empty.
    @Test func theNotesThatChangedLastShow() throws {
        let height = { try field(in: draw()).enclosingScrollView?.frame.height }, alone = try height()
        for number in 1...12 {
            clock.now += 1
            store.add(text: "Note \(number).")
        }
        store.add()
        store.search = "something else"
        let window = draw()
        #expect(!press("New Note", in: window) && !press("Note 1.", in: window))
        #expect(press("Note 12., 3 h ago", in: window) && press("Note 11., 3 h ago", in: window))
        // The rows get what is left of the card, and not the field.
        #expect(try height() == alone)
    }

    @Test func aClickShowsTheNoteInTheNotesWindow() {
        let bank = store.add(text: "Call the bank")
        store.add(text: "Buy milk")
        store.search = "milk"
        #expect(press("Call the bank", in: draw()))
        #expect(opened.windows == ["notes"] && store.selection == [bank.id] && store.search.isEmpty)
    }

    @Test func aNoteCanHaveAReminder() async throws {
        let note = store.add(text: "Call the bank"), window = draw()
        // For the mark. The menu asks too.
        #expect(reminders.asked == [ReminderSubject.id(ofNote: note.id)])
        let menu = try #require(lowestMenu(in: window))
        #expect(menu.items.map(\.title) == ["Remind Me"])
        menu.items.first?.submenu?.performActionForItem(at: 0)
        await until { !reminders.wanted.isEmpty }
        #expect(reminders.wanted == [ReminderSubject(note)])
        withExtendedLifetime(window) {}
    }

    /// What a right-click on the last row shows. The field above the rows has a menu too.
    private func lowestMenu(in window: NSWindow) -> NSMenu? {
        for height in stride(from: 5, to: 226, by: 10) {
            if let menu = menu(at: NSPoint(x: 40, y: height), in: window) { return menu }
        }
        return nil
    }
}
