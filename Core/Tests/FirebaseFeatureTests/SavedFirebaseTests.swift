import Foundation
import StorageFeature
import Testing
import TestSupport
@testable import FirebaseFeature

/// What a Tug from before has saved. If this changes, people lose what they chose, and Tug asks again for each project.
@MainActor @Suite struct SavedFirebaseTests {
    private let setup = FirebaseSetup()

    @Test func theChoicesMoveIntoTheFolder() async throws {
        let place = try Place()
        place.preferences.set("harbor", forKey: "firebaseProject")
        place.preferences.set(["harbor": "1:1:android:b2"], forKey: "firebaseApps")
        place.preferences.set("month", forKey: "firebasePeriod")
        place.preferences.set("anrs", forKey: "firebaseKind")
        place.preferences.set(["harbor"], forKey: "firebaseAllowedProjects")
        let store = setup.makeStore(try await place.open())
        await store.read()
        #expect(store.query == CrashQuery(app: .android, period: .month, kind: .anrs))
    }

    @Test func theFormatOfTheFileStays() async {
        let store = await setup.openStore("harbor", .android)
        store.period = .month
        store.kind = .anrs
        #expect(setup.storage.files["firebase.json"].map { String(decoding: $0, as: UTF8.self) } == """
            {
              "allowedProjects" : [
                "harbor"
              ],
              "apps" : {
                "harbor" : "1:1:android:b2"
              },
              "kind" : "anrs",
              "period" : "month",
              "project" : "harbor"
            }
            """)
        let next = setup.makeStore()
        await next.read()
        #expect(next.query == CrashQuery(app: .android, period: .month, kind: .anrs))
    }

    /// Tug can quit after any of them.
    @Test func eachChoiceIsSavedAtOnce() throws {
        let store = setup.makeStore()
        func saved(_ name: String) throws -> Any? {
            try (JSONSerialization.jsonObject(with: #require(setup.storage.read("firebase.json"))) as? [String: Any])?[name]
        }
        store.selectedProjectID = "harbor"
        #expect(try saved("project") as? String == "harbor")
        store.select(app: .android)
        #expect(try saved("apps") as? [String: String] == ["harbor": "1:1:android:b2"])
        store.period = .month
        #expect(try saved("period") as? String == "month")
        store.kind = .anrs
        #expect(try saved("kind") as? String == "anrs")
        store.allowReading()
        #expect(try saved("allowedProjects") as? [String] == ["harbor"])
    }

    /// As from a Tug that has more of them.
    @Test func aPeriodOrKindThatThisTugDoesNotHaveIsNotChosen() {
        setup.save(#"{"allowedProjects":["harbor"],"kind":"hangs","period":"year","project":"harbor"}"#)
        let store = setup.makeStore()
        #expect(store.period == .week && store.kind == .crashes && store.selectedProjectID == "harbor" && !store.needsPermission)
        #expect(setup.storage.setAside.isEmpty)
    }

    @Test func aFileThatCanNotBeUnderstoodIsSetAside() {
        setup.save("{ not json")
        #expect(setup.makeStore().selectedProjectID == nil && setup.storage.setAside == ["firebase.json"])
    }
}
