import SwiftUI
import Testing
import TestSupport
@testable import FirebaseFeature

@MainActor @Suite struct FirebaseWindowTests {
    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async throws {
        let setup = FirebaseSetup(), firebase = setup.firebase
        setup.defaults.set("harbor", forKey: "firebaseProject")
        setup.defaults.set(["harbor"], forKey: "firebaseAllowedProjects")
        let store = setup.makeStore()
        let window = draw(FirebaseWindow(firebase: store), size: NSSize(width: 1040, height: 720))
        // It reads by itself when it appears, first the dashboard and then the page of the issue.
        await until { window.title == "Harbor" && store.dashboard?.versions != nil }
        #expect(window.title == "Harbor")
        store.openIssue = try #require(store.dashboard?.issues.rows.first)
        await until { window.title == "a1.swift" && store.details?.events != nil }
        #expect(window.title == "a1.swift" && firebase.calls.contains("events"))
    }
}
