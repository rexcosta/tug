import SwiftUI
import Testing
import TestSupport
@testable import Shared

@MainActor @Suite struct WidgetTests {
    private struct Item: Identifiable { let id: Int }
    private final class Clicks { var rows: [Int] = [], windows: [String] = [] }
    private let clicks = Clicks()

    /// Each row is 40 points high.
    private func draw(_ count: Int, keeping kept: Int? = nil, height: CGFloat, hasWindow: Bool = true) -> NSWindow {
        let rows = WidgetRows((1...count).map(Item.init), keeping: kept) { [clicks] item in
            WidgetRow { clicks.rows.append(item.id) } label: { Text("Row \(item.id).").frame(height: 40 - 2 * WidgetRowLabel<Text>.padding) }
        }
        let window = WidgetWindow(id: "fake") { [clicks] in clicks.windows.append($0) }
        return TestSupport.draw(rows.environment(\.widgetWindow, hasWindow ? window : nil), size: NSSize(width: 300, height: height))
    }

    /// From the top to the bottom, below the title of the window.
    private func texts(in window: NSWindow) -> [String] { Array(spoken(in: window).dropFirst()) }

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

    /// Such as what comes next, below much that the person missed.
    @Test func aRowToKeepTakesThePlaceOfTheLastOneThatFits() {
        #expect(texts(in: draw(9, keeping: 6, height: 130)) == ["Row 1.", "Row 6.", "7 more"])
    }

    @Test(arguments: [1, 2]) func aRowToKeepThatFitsStaysInItsPlace(kept: Int) {
        #expect(texts(in: draw(9, keeping: kept, height: 130)) == ["Row 1.", "Row 2.", "7 more"])
        #expect(texts(in: draw(3, keeping: kept, height: 130)) == ["Row 1.", "Row 2.", "Row 3."])
    }

    @Test func withoutAWindowTheOthersAreOnlyCounted() {
        let window = draw(9, height: 130, hasWindow: false)
        #expect(press("Row 2.", in: window) && !press("7 more", in: window))
    }

    @MainActor @Observable final class Unread { var ids = Array(1...4) }

    private struct UnreadRows: View {
        let unread: Unread, clicks: Clicks

        var body: some View {
            WidgetRows(unread.ids.map(Item.init)) { item in
                WidgetRow {
                    clicks.rows.append(item.id)
                    unread.ids.removeAll { $0 == item.id }
                } label: { Text("Row \(item.id).").frame(height: 40 - 2 * WidgetRowLabel<Text>.padding) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    /// A click can take its row away, such as that of a reminder, which is read then. The second click of a double-click is on the next row.
    @Test func aDoubleClickIsOneClick() {
        let window = TestSupport.draw(UnreadRows(unread: Unread(), clicks: clicks), size: NSSize(width: 300, height: 160))
        let first = NSPoint(x: 150, y: 140)
        click(at: first, twice: true, in: window)
        #expect(clicks.rows == [1])
        click(at: first, in: window)
        #expect(clicks.rows == [1, 2])
    }

    /// All widgets that need a tool say it in the same words.
    @Test func aWidgetThatNeedsAToolSaysSo() {
        #expect(WidgetState.needsTool("the GitHub CLI") == .needsSetup("Configure the GitHub CLI to use this widget.", button: "Configure…"))
    }
}
