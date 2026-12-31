import AppKit

/// The text view of `PromptEditor`. With `acceptsDrops` false it takes no drops at all, so that files
/// dropped on it reach the view around it: a text view would type their paths into the text. An
/// NSTextView registers its drag types the first time it gets focus, so taking them away earlier does
/// not last; offering none does.
final class PlainTextView: NSTextView {
    var acceptsDrops = true
    var takesFirstCursor = true

    /// macOS gives the cursor to the first field of a window before the window shows.
    override func becomeFirstResponder() -> Bool { (takesFirstCursor || window?.isVisible == true) && super.becomeFirstResponder() }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        acceptsDrops ? super.acceptableDragTypes : []
    }
}
