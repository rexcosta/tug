import Foundation
import Shared
import Testing
@testable import NewsFeature

@MainActor @Suite struct NewsActionTests {
    @Test func anItemHasItsValuesAndTheFolderOfAllNews() async throws {
        let target = ActionTarget.news(newsItem("<p>Fast</p>"))
        #expect(target.kind == .news && target.folder == .news)
        #expect(try await target.values([]) == [
            .newsTitle: "Item 7", .newsURL: "https://example.com/7", .newsSource: "Example", .newsText: "<p>Fast</p>",
        ])
    }

    @Test func aLongTextIsCutAtItsEnd() async throws {
        let text = String(repeating: "a", count: 100_000)
        #expect(try await ActionTarget.news(newsItem(text + "b")).values([])[.newsText] == text)
    }
}
