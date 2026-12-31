import SwiftUI
import Testing
import TestSupport
@testable import Shared

@MainActor @Suite struct WidgetTests {
    private struct Item: Identifiable { let id: Int }
    private final class Clicks { var rows: [Int] = [], windows: [String] = [] }
    private let clicks = Clicks()

    /// Each row is 40 points high.
    private func draw(_ count: Int, height: CGFloat, hasWindow: Bool = true) -> NSWindow {
        let rows = WidgetRows((1...count).map(Item.init)) { [clicks] item in
            WidgetRow { clicks.rows.append(item.id) } label: { Text("Row \(item.id).").frame(height: 40 - 2 * WidgetRowLabel<Text>.padding) }
        }
        let window = WidgetWindow(id: "fake") { [clicks] in clicks.windows.append($0) }
        return TestSupport.draw(rows.environment(\.widgetWindow, hasWindow ? window : nil), size: NSSize(width: 300, height: height))
    }

    @Test func allRowsShowWhenTheyFit() {
        let window = draw(3, height: 130)
        #expect(press("Row 1.", in: window) && press("Row 3.", in: window) && clicks.rows == [1, 3])
        #expect(!press("1 more", in: window) && !press("2 more", in: window))
    }

    /// A row that is cut looks like the end of the list, and what is missing must not be a secret.
    @Test func theOthersAreCountedAndAClickOpensTheWindow() {
        let window = draw(9, height: 130)
        #expect(press("Row 2.", in: window) && !press("Row 3.", in: window))
        #expect(press("7 more", in: window) && clicks.windows == ["fake"])
    }

    /// However high the card is.
    @Test func aCardNeverHasMoreThanEightRows() {
        let window = draw(12, height: 1000)
        #expect(press("Row 8.", in: window) && !press("Row 9.", in: window) && press("4 more", in: window))
    }

    @Test func withoutAWindowTheOthersAreOnlyCounted() {
        let window = draw(9, height: 130, hasWindow: false)
        #expect(press("Row 2.", in: window) && !press("7 more", in: window))
    }

    /// All widgets that need a tool say it in the same words.
    @Test func aWidgetThatNeedsAToolSaysSo() {
        #expect(WidgetState.needsTool("the GitHub CLI") == .needsSetup("Configure the GitHub CLI to use this widget.", button: "Configure…"))
    }
}
