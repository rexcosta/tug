import Foundation

/// What a window needs to make a note from its items.
@MainActor public protocol NoteTaking: AnyObject {
    /// Makes a note with this text and copies of these files, and shows it in the Notes window.
    func makeNote(text: String, files: [URL])
}
