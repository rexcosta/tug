import Foundation
import Shared
import Testing
import TestSupport

@MainActor @Suite struct StorageTests {
    private struct Item: Codable, Equatable { var at: Date; var page: URL }
    private let item = Item(at: at("2026-12-30T10:00:00Z"), page: URL(string: "https://example.com/1")!)

    /// They can be opened in any editor, and later versions of a file can be compared line by line.
    @Test func aFileCanBeReadByPeopleToo() {
        let storage = MemoryStorage()
        storage.save(item, to: "a.json")
        #expect(storage.files["a.json"].map { String(decoding: $0, as: UTF8.self) } == """
            {
              "at" : "2026-12-30T10:00:00Z",
              "page" : "https://example.com/1"
            }
            """)
        #expect(storage.load(Item.self, from: "a.json") == item && storage.setAside.isEmpty)
    }

    @Test func aFileThatIsNotThereIsNothing() {
        let storage = MemoryStorage()
        #expect(storage.load(Item.self, from: "a.json") == nil && storage.setAside.isEmpty)
    }

    /// Otherwise the next save would replace it.
    @Test(arguments: ["", "{ not json", "[]", #"{"at":"2026-12-30T10:00:00Z"}"#])
    func aFileThatCanNotBeUnderstoodIsSetAside(content: String) {
        let storage = MemoryStorage(["a.json": Data(content.utf8)])
        #expect(storage.load(Item.self, from: "a.json") == nil && storage.setAside == ["a.json"])
        #expect(storage.load(Item.self, from: "a.json") == nil && storage.setAside == ["a.json"])
    }
}
