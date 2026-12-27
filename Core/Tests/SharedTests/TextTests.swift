import Foundation
import Shared
import Testing
import TestSupport

private let noon = at("2026-10-23T12:00:00Z")

@Suite struct TextTests {
    @Test(arguments: [
        (30, "just now"), (12 * 60, "12 min ago"), (3 * 3600, "3 h ago"), (30 * 3600, "yesterday"), (3 * 86400, "3 days ago"),
    ] as [(Double, String)])
    func timesAreShort(seconds: Double, text: String) {
        #expect(ago(noon.addingTimeInterval(-seconds), now: noon) == text)
    }

    @Test func longTextBecomesOneShortLine() {
        #expect(oneLine("a\n\n **b**   c") == "a **b** c")
        #expect(oneLine(String(repeating: "x", count: 130)) == String(repeating: "x", count: 119) + "…")
    }
}
