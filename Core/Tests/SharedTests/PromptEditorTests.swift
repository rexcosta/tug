import SwiftUI
import Testing
import TestSupport
@testable import Shared

@MainActor @Suite(.timeLimit(.minutes(1))) struct PromptEditorTests {
    @MainActor @Observable final class Page { var text = "" }

    private struct Host: View {
        @Bindable var page: Page

        var body: some View { PromptEditor(text: $page.text, inserter: PromptInserter()) }
    }

    private let page = Page()

    private func draw() throws -> (window: NSWindow, editor: NSTextView) {
        let window = TestSupport.draw(Host(page: page))
        return (window, try #require(views(NSTextView.self, in: window.contentView).first))
    }
    private func type(_ text: String, in editor: NSTextView) { editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }

    /// Tug saves what the person sees.
    @Test func anUndoAndARedoCountToo() throws {
        let (window, editor) = try draw()
        type("Call the bank", in: editor)
        #expect(page.text == "Call the bank")
        window.undoManager?.undo()
        #expect(editor.string.isEmpty && page.text.isEmpty)
        window.undoManager?.redo()
        #expect(editor.string == "Call the bank" && page.text == "Call the bank")
    }

    /// Such as one from an older version. An undo would look in it for what was typed before, and throw an exception.
    @Test func aTextFromElsewhereCanNotBeUndone() async throws {
        let (window, editor) = try draw()
        type("Call the bank", in: editor)
        #expect(window.undoManager?.canUndo == true)
        page.text = "Buy"
        await until { editor.string == "Buy" }
        #expect(editor.string == "Buy" && window.undoManager?.canUndo == false)
    }
}
