import SwiftUI

/// A part of the dashboard, which answers one question at a glance, such as "Did anything come out that I want to read?".
///
/// Each widget is a type in the folder of its feature, and `App/Widgets.swift` lists them all. It gets the store of its feature, says what
/// there is to show, and draws only that. The dashboard does what is the same for all of them: the card with the title, the words in place of
/// the content, what went wrong, and when to read again. So a widget has no card, no spinner and no timer of its own.
@MainActor public protocol DashboardWidget {
    associatedtype Content: View

    /// Such as "news.unread". It never changes, because it is what Tug will know the widget by when it saves something about it.
    var id: String { get }
    /// A few words, for one line.
    var title: String { get }
    /// The name of an SF Symbol.
    var symbol: String { get }
    /// The window of the feature. A click on the title opens it, and so does the button for the setup. Nil when the feature has no window.
    var windowID: String? { get }

    /// What there is to show. The dashboard follows the stores that this reads.
    var state: WidgetState { get }
    /// Shows only while `state` is `ready`. For a list, use `WidgetRows`: a card has room for a few rows.
    @ViewBuilder var content: Content { get }

    /// Why the last reading failed, as a whole sentence. What an earlier one found stays, and this shows under it.
    var problem: String? { get }
    /// When the last good reading was.
    var readAt: Date? { get }

    /// How often the dashboard calls `refresh` while someone can see it. After a failure, it tries again sooner. It can change, such as while a
    /// tool is missing, and then counts from the next pause. Nil for a feature that reads by itself, or that has everything in memory.
    var refreshInterval: Duration? { get }
    /// Reads again what the widget shows, and returns when that is done. It looks for a tool that was missing, too. The dashboard never calls
    /// it twice at the same time.
    func refresh() async
    /// Whether `refresh` takes only a moment. Then the dashboard shows no spinner for it, which would only flicker.
    var isQuick: Bool { get }
    /// What else the button for the setup does, before it opens the window. Most windows show the steps by themselves.
    func setUp()
}

extension DashboardWidget {
    public var problem: String? { nil }
    public var readAt: Date? { nil }
    public var refreshInterval: Duration? { nil }
    public func refresh() async {}
    public var isQuick: Bool { false }
    public func setUp() {}
}

/// What a widget has to show.
public enum WidgetState: Equatable, Sendable {
    /// Nothing, until the person does something. The first text says what, as a whole sentence, and `button` takes them there.
    case needsSetup(String, button: String)
    /// Nothing was read yet.
    case loading
    /// There is nothing, and that is the answer. The text says so, as a whole sentence, such as "Nobody waits for your review."
    case empty(String)
    /// The content.
    case ready

    /// The tool of the feature is missing, or has no login. Its name goes into a sentence, such as "the GitHub CLI".
    public static func needsTool(_ tool: String) -> WidgetState {
        .needsSetup("Configure \(tool) to use this widget.", button: "Configure…")
    }
}
