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
    let inserter: PromptInserter
    /// Puts the cursor in the text once the view is in a window, as for a new note.
    let focusOnAppear: Bool
    /// False lets dropped files reach the view around it: a text view would type their paths instead.
    let acceptsDrops: Bool

    public init(text: Binding<String>, inserter: PromptInserter, focusOnAppear: Bool = false, acceptsDrops: Bool = true) {
        _text = text
        self.inserter = inserter
        self.focusOnAppear = focusOnAppear
        self.acceptsDrops = acceptsDrops
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = PlainTextView.scrollableTextView()
        scrollView.borderType = .bezelBorder
        let textView = scrollView.documentView as! PlainTextView
        textView.acceptsDrops = acceptsDrops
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
        inserter.textView = textView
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
        if textView.string != text { textView.string = text }
        inserter.textView = textView
    }

    public func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        public func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }
    }
}
