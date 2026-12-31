import AppKit
import SwiftUI

/// The rule of a reminder, while the person writes it.
public struct RuleDraft: Equatable, Sendable {
    public static let amounts = 0...999
    /// What the fields start with.
    public static let start = RuleDraft(ReminderRule(2, .days, .before))

    public var amount: String
    public var unit: ReminderRule.Unit
    public var side: ReminderRule.Side

    public init(_ rule: ReminderRule) { (amount, unit, side) = (String(rule.amount), rule.unit, rule.side) }

    /// Nil while the amount is none that it can have.
    public var rule: ReminderRule? { AmountField.amount(amount, in: Self.amounts).map { ReminderRule($0, unit, side) } }
}

/// "[2] [weeks] [before]", and when that is.
public struct RuleFields: View {
    @Binding var draft: RuleDraft
    /// When a reminder with this rule comes, in words. Nil when that is over.
    let time: (ReminderRule) -> String?

    public init(draft: Binding<RuleDraft>, time: @escaping (ReminderRule) -> String?) {
        _draft = draft
        self.time = time
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                AmountField(text: $draft.amount, range: RuleDraft.amounts)
                Picker("Unit", selection: $draft.unit) {
                    ForEach(ReminderRule.Unit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Before or after", selection: $draft.side) {
                    ForEach(ReminderRule.Side.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            .labelsHidden()
            .fixedSize()
            Text(line).font(.callout).foregroundStyle(.secondary).fixedSize()
        }
    }

    private var line: String {
        guard let rule = draft.rule else { return "Enter a number from \(RuleDraft.amounts.lowerBound) to \(RuleDraft.amounts.upperBound)." }
        return time(rule) ?? "That time is already over."
    }
}

/// A number that the person can type. It is a text, because a number field gives its value only once the person leaves it, and so Return would
/// use the old one.
public struct AmountField: View {
    @Binding var text: String
    let range: ClosedRange<Int>

    public init(text: Binding<String>, range: ClosedRange<Int>) {
        _text = text
        self.range = range
    }

    /// Nil when the text is no number of this range.
    nonisolated public static func amount(_ text: String, in range: ClosedRange<Int>) -> Int? {
        Int(text.trimmingCharacters(in: .whitespaces)).flatMap { range.contains($0) ? $0 : nil }
    }

    public var body: some View {
        TextField("Amount", text: $text)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .frame(width: 56)
        Stepper("Amount", value: Binding(get: { Self.amount(text, in: range) ?? 1 }, set: { text = String($0) }), in: range).labelsHidden()
    }
}

/// Ends the typing in all fields of a window. Until then, a date field keeps a typed 2 for a moment, because it could become a 20.
@MainActor public final class Typing {
    fileprivate weak var view: NSView?

    public init() {}

    public func end() { view?.window?.makeFirstResponder(nil) }
}

extension View {
    /// Tells `Typing` which window this is.
    public func endsTyping(_ typing: Typing) -> some View { background(TypingView(typing: typing)) }
}

private struct TypingView: NSViewRepresentable {
    let typing: Typing

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { typing.view = view }
}
