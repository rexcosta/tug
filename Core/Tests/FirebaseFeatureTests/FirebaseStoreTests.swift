import Foundation
import Shared
import Testing
import TestSupport
@testable import FirebaseFeature

/// A store with a fake `firebase`, a clock that stands still, and settings that last as long as the test.
@MainActor struct FirebaseSetup {
    final class Clock { var now = at("2026-12-24T10:00:00Z") }

    let firebase = FakeFirebase()
    let clock = Clock()
    let storage = MemoryStorage()

    /// As if the person had chosen this before the last quit.
    func save(_ json: String) { storage.write(Data(json.utf8), to: "firebase.json") }

    func makeStore(_ other: (any Storage)? = nil) -> FirebaseStore {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return FirebaseStore(
            account: firebase, projects: firebase, apps: firebase, crashlytics: firebase, storage: other ?? storage, now: { [clock] in clock.now },
            calendar: calendar
        )
    }

    /// One that shows the crashes of an app, with everything read.
    func openStore(_ project: String = "harbor", _ app: Firebase.AppID = .iOS) async -> FirebaseStore {
        let store = makeStore()
        store.selectedProjectID = project
        store.select(app: app)
        store.allowReading()
        await store.read()
        return store
    }
}

@MainActor @Suite struct FirebaseStoreTests {
    private let setup = FirebaseSetup()
    private var firebase: FakeFirebase { setup.firebase }

    // MARK: Projects and apps

    @Test func theProjectsAreReadWhenTheWindowOpensAndNoneIsSelected() async {
        let store = setup.makeStore()
        #expect(store.projects == nil && firebase.calls.isEmpty)
        firebase.projects += [Firebase.Project(id: "z-10", number: "3", name: "app 10", defaultSite: nil), Firebase.Project(id: "z-9", number: "4", name: "App 9", defaultSite: nil)]
        await store.read()
        #expect(store.projects?.map(\.title) == ["App 9", "app 10", "Harbor", "lumen"])
        #expect(store.selectedProjectID == nil && firebase.calls == ["projects"] && !store.isReading)
    }

    @Test func theFirstAppIsSelectedUntilThePersonChoosesAnother() async {
        let store = setup.makeStore()
        store.selectedProjectID = "harbor"
        #expect(store.apps == nil && store.selectedApp == nil)
        await store.read()
        #expect(store.apps?.map(\.id) == [.iOS, .android] && store.selectedApp?.id == .iOS)
        store.select(app: .android)
        #expect(store.selectedApp?.id == .android)
    }

    @Test func aProjectCanHaveNoApps() async {
        firebase.apps["harbor"] = []
        let store = await setup.openStore()
        #expect(store.apps == [] && store.selectedApp == nil && store.dashboard == nil && firebase.reports.isEmpty)
    }

    @Test func whyTheProjectsOrTheAppsCantBeReadShows() async {
        firebase.failures = ["projects": .failed("No network"), "apps": .timedOut]
        let store = await setup.openStore()
        #expect(store.projects == nil && store.projectsProblem == "No network")
        #expect(store.apps == nil && store.appsProblem == "Firebase took too long to answer" && firebase.reports.isEmpty)

        firebase.failures = [:]
        store.refresh()
        await store.read()
        #expect(store.projects?.count == 2 && store.projectsProblem == nil && store.apps?.count == 2 && store.appsProblem == nil)
    }

    @Test func aProjectThatTheAccountNoLongerSeesIsNoLongerSelected() async {
        let store = await setup.openStore()
        firebase.projects.removeAll { $0.id == "harbor" }
        store.refresh()
        await store.read()
        #expect(store.selectedProjectID == nil && store.dashboard == nil)
    }

    /// Without the list, Tug can't tell if the project is gone.
    @Test func theProjectStaysSelectedWhenTheListCantBeRead() async {
        firebase.failures = ["projects": .timedOut]
        let store = await setup.openStore()
        #expect(store.selectedProjectID == "harbor" && store.dashboard != nil)
    }

    @Test func theSelectionIsRemembered() async {
        let store = await setup.openStore("harbor", .android)
        store.period = .month
        store.kind = .anrs
        store.selectedProjectID = "lumen"
        await store.read()

        let next = setup.makeStore()
        #expect(next.selectedProjectID == "lumen" && next.period == .month && !next.isReading)
        next.selectedProjectID = "harbor"
        await next.read()
        #expect(next.selectedApp?.id == .android && next.kind == .anrs)
    }

    /// Firebase doesn't tell the errors of a web app apart, and only Android has ANRs.
    @Test func anAppShowsOnlyAKindThatItHas() async {
        let store = await setup.openStore("harbor", .android)
        store.kind = .anrs
        store.select(app: .iOS)
        #expect(store.kind == .crashes)
        store.selectedProjectID = "lumen"
        await store.read()
        #expect(store.selectedApp?.id == .web && store.kind == .all)
        store.selectedProjectID = "harbor"
        store.select(app: .android)
        #expect(store.kind == .anrs)
    }

    // MARK: Permission

    /// The first read can turn on an API in the project.
    @Test func noCrashesAreReadBeforeThePersonAllowsIt() async {
        let store = setup.makeStore()
        store.selectedProjectID = "harbor"
        await store.read()
        #expect(store.needsPermission && store.apps?.count == 2 && firebase.reports.isEmpty && store.dashboard == nil)

        store.allowReading()
        await store.read()
        #expect(!store.needsPermission && store.dashboard != nil)
        store.selectedProjectID = "lumen"
        await store.read()
        #expect(store.needsPermission && !firebase.reports.contains { $0.app == .web })

        let next = setup.makeStore()
        next.selectedProjectID = "harbor"
        #expect(!next.needsPermission)
    }

    // MARK: Setup

    @Test func withoutFirebaseTheWindowOpensWithTheSetup() async {
        firebase.isInstalled = false
        firebase.failures = ["projects": .notInstalled]
        let store = setup.makeStore()
        #expect(store.setupProblem == .missing)
        await store.read()
        #expect(store.setupProblem == .missing && firebase.calls == ["projects"])
    }

    /// The person installed it in Terminal, and comes back to Tug.
    @Test func theSetupIsCheckedAgainWhenTugComesToTheFront() async {
        firebase.isInstalled = false
        firebase.failures = ["projects": .notInstalled]
        let store = setup.makeStore()
        firebase.failures = ["projects": .loggedOut]
        await store.recheckSetup()
        #expect(store.setupProblem == .loggedOut)
        firebase.failures = [:]
        await store.recheckSetup()
        #expect(store.setupProblem == nil && store.projects?.count == 2)
        firebase.forgetCalls()
        await store.recheckSetup()
        #expect(firebase.calls.isEmpty)
    }

    @Test func aFirebaseThatIsTooOldSaysWhich() async {
        firebase.failures = ["projects": .outdated("firebase 15.1.0")]
        let store = setup.makeStore()
        await store.read()
        #expect(store.setupProblem == .outdated("firebase 15.1.0") && store.projectsProblem == nil)
    }

    @Test func aLoginTakesTwoStepsAndThenTheProjectsShow() async {
        firebase.failures = ["projects": .loggedOut]
        let store = setup.makeStore()
        await store.read()
        await store.startLogin()
        #expect(store.loginState == .waiting(Firebase.LoginSession(id: "5D3AB", url: URL(string: "https://auth.example.com/login")!)))
        // Coming back from the browser with the code changes nothing.
        await store.recheckSetup()
        #expect(firebase.calls == ["projects", "login"])

        firebase.failures = [:]
        await store.finishLogin(code: " 4/abc ")
        #expect(store.loginState == .idle && store.setupProblem == nil && store.projects?.count == 2)
        #expect(firebase.calls == ["projects", "login", "code  4/abc ", "projects"])
    }

    /// `firebase` ends the login after a wrong code.
    @Test func afterAWrongCodeTheLoginStartsAgain() async {
        firebase.failures = ["projects": .loggedOut, "code": .failed("Invalid code")]
        let store = setup.makeStore()
        await store.read()
        await store.startLogin()
        await store.finishLogin(code: "x")
        #expect(store.loginState == .idle && store.loginError == "Invalid code" && store.setupProblem == .loggedOut)
        await store.startLogin()
        #expect(store.loginError == nil)
    }

    @Test func aLoginThatCantStartSaysWhy() async {
        firebase.failures = ["login": .timedOut]
        let store = setup.makeStore()
        await store.startLogin()
        #expect(store.loginState == .idle && store.loginError == "Firebase took too long to answer")
    }

    @Test func aCancelledLoginDoesntComeBack() async {
        let gate = Gate()
        firebase.beforeAnswer = { if $0 == "login" { await gate.pass() } }
        let store = setup.makeStore()
        let login = Task { await store.startLogin() }
        await gate.waitForArrival()
        #expect(store.loginState == .starting)
        store.cancelLogin()
        await gate.open()
        await login.value
        #expect(store.loginState == .idle && store.loginError == nil)
    }

    /// Both are asked for at the same time. So the projects can still come after another answer has said that nobody is logged in anymore.
    @Test func projectsThatComeLaterDoNotHideThatTheLoginIsGone() async {
        let store = await setup.openStore(), gate = Gate()
        firebase.failures = ["appSummary": .loggedOut]
        firebase.beforeAnswer = { if $0 == "projects" { await gate.pass() } }
        store.refresh()
        let reading = Task { await store.read() }
        await until { store.setupProblem != nil }
        await gate.open()
        await reading.value
        #expect(store.setupProblem == .loggedOut)
    }

    /// The new login can be another account, which may not see the same.
    @Test func anotherLoginForgetsWhatTheOneBeforeSaw() async {
        let store = await setup.openStore()
        #expect(store.dashboard != nil)
        firebase.failures = ["appSummary": .loggedOut]
        store.refresh()
        await store.read()
        #expect(store.setupProblem == .loggedOut && store.dashboardProblem == nil)

        firebase.failures = ["topIssues": .notFound]
        await store.finishLoginFromTheStart()
        #expect(store.setupProblem == nil && store.dashboard == nil && store.dashboardProblem == "Not found, or this account can't see it")
    }
}

extension FirebaseStore {
    fileprivate func finishLoginFromTheStart() async {
        await startLogin()
        await finishLogin(code: "4/abc")
    }
}
