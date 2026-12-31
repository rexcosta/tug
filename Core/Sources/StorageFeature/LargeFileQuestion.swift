import AppKit
import Shared

/// What the person chose for large attachments. It is in `tug.json`, so that it comes along to another Mac.
struct LargeFileRule: Equatable {
    enum Choice: String, CaseIterable {
        case ask
        /// In `Large Files`, without older versions.
        case apart
        /// With the other files, in git.
        case versions
    }

    static let limits: [Int64] = [1, 5, 10, 25, 50, 100].map { $0 * 1_000_000 }
    /// Files with more bytes are always in `Large Files`: git is slow with them, and GitHub refuses them. The package has the same limit.
    static let most: Int64 = 100_000_000

    /// A file with more bytes counts as large.
    var over = FolderStorage.large
    var choice = Choice.ask

    init(over: Int64 = FolderStorage.large, choice: Choice = .ask) { (self.over, self.choice) = (over, choice) }

    /// What `tug.json` says. A Tug from before the choice wrote nothing about it, and a later one can know more.
    init(in text: Data?) {
        self.init()
        guard let mark = text.flatMap({ try? JSONDecoder().decode(Marker.self, from: $0) }) else { return }
        if let over = mark.largeOver, Self.limits.contains(over) { self.over = over }
        if let choice = mark.largeFiles.flatMap(Choice.init) { self.choice = choice }
    }
}

/// What Tug asks when someone attaches a large file.
struct LargeFileQuestion: Equatable, Sendable {
    struct File: Equatable, Sendable {
        let name: String
        let size: Int64
    }
    struct Answer: Equatable, Sendable {
        let keepsVersions: Bool
        /// Also for later files.
        let isForAll: Bool
    }

    let files: [File]
    let over: Int64

    var title: String {
        files.count == 1 ? "“\(files[0].name)” has \(fileSize(files[0].size))" : "\(files.count) files are over \(fileSize(over))"
    }

    var text: String {
        let isOne = files.count == 1
        return """
            Where do you want to keep \(isOne ? "it" : "them")?

            In Large Files, \(isOne ? "it takes up its size" : "they take up their size") once. If you change \(isOne ? "the file, there is no older version of it" : "one, there is no older version of it").

            In git, Tug keeps \(isOne ? "its" : "their") older versions too. That takes \(isOne ? "its" : "their") size a second time, and again with each change.
            """
    }

    /// A sheet, and nothing that Tug waits for: this comes from a task. Without a window, the file goes to `Large Files`, which can't fill the
    /// history. Nil when the person cancels.
    /// `name`: the window that shows the files.
    @MainActor static func ask(_ question: LargeFileQuestion, in name: String?) async -> Answer? {
        guard let window = await window(named: name) else { return Answer(keepsVersions: false, isForAll: false) }
        let alert = NSAlert()
        (alert.messageText, alert.informativeText, alert.showsSuppressionButton) = (question.title, question.text, true)
        alert.suppressionButton?.title = "Don’t ask again"
        for button in ["Keep in Large Files", "Keep in Git", "Cancel"] { alert.addButton(withTitle: button) }
        let response = await withCheckedContinuation { done in
            alert.beginSheetModal(for: window) { done.resume(returning: $0) }
        }
        let isForAll = alert.suppressionButton?.state == .on
        return switch response {
        case .alertFirstButtonReturn: Answer(keepsVersions: false, isForAll: isForAll)
        case .alertSecondButtonReturn: Answer(keepsVersions: true, isForAll: isForAll)
        default: nil
        }
    }

    /// Waits for the window, which may only be on its way, and for another question in it. After 2 seconds without it, any window will do.
    @MainActor private static func window(named name: String?) async -> NSWindow? {
        var tries = 0
        while let name, tries < 20 {
            if let window = window(named: name, in: NSApp.windows), window.isVisible {
                if window.attachedSheet == nil { return window }
            } else { tries += 1 }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return NSApp.orderedWindows.first { $0.isVisible && $0.canBecomeMain && !($0 is NSPanel) && $0.attachedSheet == nil }
    }

    /// SwiftUI gives a window the ID of its scene.
    @MainActor static func window(named name: String, in windows: [NSWindow]) -> NSWindow? { windows.first { $0.identifier?.rawValue == name } }
}
