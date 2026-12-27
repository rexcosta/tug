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
        let frame = Firebase.CrashEvent.Frame(symbol: "Cart.pay()", file: "Cart.swift", line: 128, library: "Harbor", isBlamed: true)
        firebase.crashEvents = [crashEvent("e1", traces: [
            .init(source: .thread, name: "main", title: nil, subtitle: nil, message: nil, isCrashed: true, isBlamed: false, frames: [frame]),
        ])]
        let store = setup.makeStore()
        let window = draw(FirebaseWindow(firebase: store), size: NSSize(width: 1040, height: 720))
        // It reads by itself when it appears, first the dashboard and then the page of the issue.
        await until { window.title == "Harbor" && store.dashboard?.versions != nil }
        #expect(window.title == "Harbor")
        store.openIssue = try #require(store.dashboard?.issues.rows.first)
        await until { window.title == "a1.swift" && store.details?.events != nil }
        // Now it draws the stack trace.
        window.layoutIfNeeded()
        #expect(window.title == "a1.swift" && store.details?.events?.count == 1)
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(FirebaseWindow.id == "firebase") }
}
