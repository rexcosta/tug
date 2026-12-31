import AppKit
import SwiftUI

/// Puts a variable where the cursor is in the prompt.
@MainActor
public final class PromptInserter {
    weak var textView: NSTextView?

    public init() {}

    public func insert(_ token: String) {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
        textView.insertText(token, replacementRange: textView.selectedRange())
    }

    /// Ends the typing in all fields of the window. Until then, a date field keeps a typed 2 for a moment, because it could become a 20.
    public func endEditing() { textView?.window?.makeFirstResponder(nil) }
}

/// A plain text field for prompts, with the cursor that `PromptInserter` needs: SwiftUI's
/// `TextEditor` has none before macOS 15. macOS would also turn `"` and `--` into other
/// characters, which a prompt must keep.
public struct PromptEditor: NSViewRepresentable {
    @Binding var text: String
    let inserter: PromptInserter?
    /// What VoiceOver calls it.
    let label: String?
    /// Puts the cursor in the text once the view is in a window, as for a new note.
    let focusOnAppear: Bool
    /// False keeps the cursor out of the text until the person clicks it, where they open the window for other things too.
    let takesFirstCursor: Bool
    /// False lets dropped files reach the view around it: a text view would type their paths instead.
    let acceptsDrops: Bool

    public init(
        text: Binding<String>, inserter: PromptInserter? = nil, label: String? = nil, focusOnAppear: Bool = false, takesFirstCursor: Bool = true,
        acceptsDrops: Bool = true
    ) {
        _text = text
        self.inserter = inserter
        self.label = label
        self.focusOnAppear = focusOnAppear
        self.takesFirstCursor = takesFirstCursor
        self.acceptsDrops = acceptsDrops
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = PlainTextView.scrollableTextView()
        scrollView.borderType = .bezelBorder
        let textView = scrollView.documentView as! PlainTextView
        textView.acceptsDrops = acceptsDrops
        textView.takesFirstCursor = takesFirstCursor
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.string = text
        textView.delegate = context.coordinator
        if let label { textView.setAccessibilityLabel(label) }
        context.coordinator.textView = textView
        inserter?.textView = textView
        if focusOnAppear {
            // SwiftUI puts the view in its window after this returns.
            Task { @MainActor in textView.window?.makeFirstResponder(textView) }
        }
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let textView = scrollView.documentView as? NSTextView else { return }
        // Setting the same text again would move the cursor to the end.
        if textView.string != text {
            textView.string = text
            // An undo would look in the new text for what was typed before, and take away something else, or throw an exception.
            textView.undoManager?.removeAllActions()
        }
        inserter?.textView = textView
    }

    public func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        weak var textView: NSTextView?

        init(text: Binding<String>) {
            self.text = text
            super.init()
            for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(didUndo), name: name, object: nil)
            }
        }

        public func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }

        /// With the newer layout manager of macOS, TextKit 2, a text view doesn't say that an undo or a redo changed its text.
        @objc private func didUndo(_ notification: Notification) {
            guard let textView, let manager = textView.undoManager, manager === notification.object as? UndoManager else { return }
            if text.wrappedValue != textView.string { text.wrappedValue = textView.string }
        }
    }
}
