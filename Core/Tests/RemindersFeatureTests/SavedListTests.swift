import Foundation
import Shared
import Testing
import TestSupport
@testable import RemindersFeature

/// A file with a list, such as `reminders.json`.
@MainActor @Suite struct SavedListTests {
    private struct Item: Codable, Equatable { var name: String }
    private struct File: Codable { var items: SavedList<Item> }

    private func load(_ items: String) -> (file: File?, storage: MemoryStorage) {
        let storage = MemoryStorage(["a.json": Data(#"{"items":\#(items)}"#.utf8)])
        return (storage.load(File.self, from: "a.json"), storage)
    }

    /// Whatever a newer Tug has written there.
    @Test func whatCanNotBeReadIsSavedAsItWas() throws {
        let (file, storage) = load(#"[{"name":"a"},{"name":7},[1,-2.5,12345678901234567890,0.1,true,false,null,"é / \"x\"\n"],{"name":"b"},{"more":{"list":[[],{}]}},"c",null]"#)
        var changed = try #require(file)
        #expect(changed.items.readable == [Item(name: "a"), Item(name: "b")] && changed.items.unreadableCount == 5)
        changed.items.readable = [Item(name: "new")]
        storage.save(changed, to: "a.json")
        #expect(storage.files["a.json"].map { String(decoding: $0, as: UTF8.self) } == #"""
            {
              "items" : [
                {
                  "name" : "new"
                },
                {
                  "name" : 7
                },
                [
                  1,
                  -2.5,
                  12345678901234567890,
                  0.1,
                  true,
                  false,
                  null,
                  "é / \"x\"\n"
                ],
                {
                  "more" : {
                    "list" : [
                      [

                      ],
                      {

                      }
                    ]
                  }
                },
                "c",
                null
              ]
            }
            """#)
    }

    /// Then nobody can say what was in it.
    @Test(arguments: [#"{"name":"a"}"#, "null", #""a""#]) func whatIsNoListIsSetAside(_ items: String) {
        let (file, storage) = load(items)
        #expect(file == nil && storage.setAside == ["a.json"])
    }
}
