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

    /// Each of these has views that show only then.
    @Test func eachStepNeedsOnlyWhatItIsGiven() async {
        await show { $0.setupProblem == .missing } after: { $0.firebase.failures = ["projects": .notInstalled] }
        await show { $0.projects?.count == 2 && $0.selectedProjectID == nil }
        await show { $0.needsPermission && $0.apps != nil } after: { $0.defaults.set("harbor", forKey: "firebaseProject") }
        await show { $0.appsProblem != nil } after: {
            $0.defaults.set("harbor", forKey: "firebaseProject")
            $0.firebase.failures = ["apps": .timedOut]
        }
        await show { $0.dashboard?.summary.isSilent == true } after: {
            $0.defaults.set("harbor", forKey: "firebaseProject")
            $0.defaults.set(["harbor"], forKey: "firebaseAllowedProjects")
            $0.firebase.rows = { _ in [] }
        }
    }

    @Test func theLoginNeedsOnlyWhatItIsGiven() async {
        let setup = FirebaseSetup()
        setup.firebase.failures = ["projects": .loggedOut]
        let store = setup.makeStore()
        let window = draw(FirebaseWindow(firebase: store))
        await until { store.setupProblem == .loggedOut }
        window.layoutIfNeeded()
        await store.startLogin()
        window.layoutIfNeeded()
        #expect(store.loginState != .idle)
    }

    private func show(_ isThere: (FirebaseStore) -> Bool, after prepare: (FirebaseSetup) -> Void = { _ in }) async {
        let setup = FirebaseSetup()
        prepare(setup)
        let store = setup.makeStore()
        let window = draw(FirebaseWindow(firebase: store))
        await until { isThere(store) }
        window.layoutIfNeeded()
        #expect(isThere(store))
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(FirebaseWindow.id == "firebase") }
}
