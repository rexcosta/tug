import SwiftUI

/// The window of the feature that a widget belongs to. The content of the widget can open it too, such as for a click on a row.
public struct WidgetWindow: Equatable {
    let id: String
    private let openWindow: @MainActor (String) -> Void

    /// `openWindow` gets the ID.
    public init(id: String, openWindow: @escaping @MainActor (String) -> Void) {
        self.id = id
        self.openWindow = openWindow
    }

    @MainActor public func open() { openWindow(id) }

    public static func == (one: WidgetWindow, other: WidgetWindow) -> Bool { one.id == other.id }
}

extension EnvironmentValues {
    /// Nil when the feature has no window.
    @Entry public var widgetWindow: WidgetWindow?
}

/// The rows of a widget: as many as fit in its card. When there are more, a line says how many, and opens the window of the feature.
public struct WidgetRows<Item: Identifiable, Row: View>: View {
    @Environment(\.widgetWindow) private var window
    let items: [Item]
    let kept: Item.ID?
    let row: (Item) -> Row

    private static var most: Int { 8 }

    /// The one to keep always has a row. When it isn't one of the first, it takes the place of the last one that fits.
    public init(_ items: [Item], keeping kept: Item.ID? = nil, @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.kept = kept
        self.row = row
    }

    public var body: some View {
        ViewThatFits(in: .vertical) {
            ForEach((1...max(1, min(items.count, Self.most))).reversed(), id: \.self) { first($0) }
        }
    }

    private func first(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown(count)) { row($0) }
            if count < items.count { others(items.count - count) }
        }
    }

    private func shown(_ count: Int) -> ArraySlice<Item> {
        let first = items.prefix(count)
        guard let kept = items.dropFirst(count).first(where: { $0.id == kept }) else { return first }
        return first.dropLast() + [kept]
    }

    @ViewBuilder private func others(_ count: Int) -> some View {
        let text = Text("\(count) more").font(.callout).foregroundStyle(.secondary)
        if let window { WidgetRow(action: window.open) { text } } else { WidgetRowLabel { text } }
    }
}

/// A row of a widget that does something when the person clicks it.
public struct WidgetRow<Label: View>: View {
    let action: () -> Void
    let label: Label
    @State private var isHovered = false

    public init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.action = action
        self.label = label()
    }

    public var body: some View {
        Button {
            if !isSecondClick { action() }
        } label: {
            WidgetRowLabel { label }.padding(.horizontal, 6).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(.quaternary.opacity(isHovered ? 0.5 : 0), in: .rect(cornerRadius: 6))
        .onHover { isHovered = $0 }
        // The text is in line with the title of the card, and only the background is wider.
        .padding(.horizontal, -6)
    }

    /// After the first click of a double-click, another row can be under the pointer, because the first one has left.
    private var isSecondClick: Bool {
        // Return and VoiceOver press a row too, and their events have no number of clicks.
        guard let event = NSApplication.shared.currentEvent, event.type == .leftMouseUp else { return false }
        return event.clickCount > 1
    }
}

/// The place of a row, which is the same whether a click does something or not.
struct WidgetRowLabel<Content: View>: View {
    @ViewBuilder let content: Content

    static var padding: CGFloat { 4 }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Self.padding)
    }
}
