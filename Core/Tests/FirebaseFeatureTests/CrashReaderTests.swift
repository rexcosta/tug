import Foundation
import Testing
import TestSupport
@testable import FirebaseFeature

@Suite struct CrashReaderTests {
    private let firebase = FakeFirebase()
    private var reader: CrashReader { CrashReader(client: firebase) }
    private let time = DateInterval(start: at("2026-12-18T00:00:00Z"), end: at("2026-12-24T10:00:00Z"))

    private func query(_ app: Firebase.AppID = .iOS, _ kind: CrashKind = .crashes) -> CrashQuery { CrashQuery(app: app, period: .week, kind: kind) }

    // MARK: The numbers on top

    @Test func theNumbersOfCrashesNeedOneReport() async throws {
        #expect(try await reader.summary(of: query(), in: time) == CrashSummary(events: 154, affectedUsers: 2, crashFreeUsers: 99.5, crashFreeSessions: 99.5))
        #expect(firebase.reports == [.init(name: .appSummary, app: .iOS, issue: nil, start: time.start, end: time.end, kinds: [.crash], limit: 1)])
    }

    /// Firebase takes the users with any event that the filter lets through off the crash-free ones.
    @Test(arguments: [(CrashKind.nonFatals, [Firebase.CrashIssue.Kind.nonFatal]), (.anrs, [.anr]), (.all, [])])
    func theCrashFreeNumbersAreAlwaysAboutCrashes(_ kind: CrashKind, _ filter: [Firebase.CrashIssue.Kind]) async throws {
        firebase.rows = { [row(nil, events: $0.kinds == [.crash] ? 3 : 50, users: 7, crashFree: $0.kinds == [.crash] ? 99.5 : 1)] }
        #expect(try await reader.summary(of: query(.android, kind), in: time) == CrashSummary(events: 50, affectedUsers: 7, crashFreeUsers: 99.5, crashFreeSessions: 99.5))
        #expect(Set(firebase.reports.map(\.kinds)) == [[.crash], filter] && firebase.reports.count == 2)
    }

    /// `firebase` refuses kinds for a web app.
    @Test func aWebAppHasNoKindsAndNoCrashFreeNumbers() async throws {
        #expect(try await reader.summary(of: query(.web, .all), in: time) == CrashSummary(events: 154, affectedUsers: 2))
        #expect(firebase.reports.map(\.kinds) == [[]])
    }

    @Test func aReportWithoutRowsCountsNothing() async throws {
        firebase.rows = { _ in [] }
        #expect(try await reader.summary(of: query(), in: time) == CrashSummary())
        #expect(try await reader.events(of: query(), in: time) == 0)
    }

    @Test func whatFirebaseSaysAboutAFailureComesThrough() async {
        firebase.failures = ["appSummary": .failed("The caller does not have permission")]
        await #expect(throws: Firebase.Error.failed("The caller does not have permission")) { try await reader.summary(of: query(.iOS, .all), in: time) }
    }

    @Test func aBarCountsTheEventsOfItsTime() async throws {
        let day = DateInterval(start: at("2026-12-20T00:00:00Z"), end: at("2026-12-21T00:00:00Z"))
        #expect(try await reader.events(of: query(.iOS, .nonFatals), in: day) == 24)
        #expect(firebase.reports == [.init(name: .appSummary, app: .iOS, issue: nil, start: day.start, end: day.end, kinds: [.nonFatal], limit: 1)])
    }

    // MARK: Lists

    @Test func theIssueWithTheMostEventsComesFirst() async throws {
        firebase.totalRows = 340
        firebase.rows = { _ in [
            row(.issue(crashIssue("few")), events: 2, users: 2), row(.issue(crashIssue("many")), events: 9, users: 1),
            row(.issue(crashIssue("few, more users")), events: 2, users: 5), row(.other("country"), events: 99),
        ] }
        let issues = try await reader.issues(of: query(.iOS, .nonFatals), in: time)
        #expect(issues.rows.map(\.id) == ["many", "few, more users", "few"] && issues.rows[0].events == 9 && issues.rows[1].affectedUsers == 5)
        #expect(issues.total == 340)
        #expect(firebase.reports == [.init(name: .topIssues, app: .iOS, issue: nil, start: time.start, end: time.end, kinds: [.nonFatal], limit: 100)])
    }

    @Test func withoutATotalTheRowsAreAll() async throws {
        #expect(try await reader.issues(of: query(), in: time).total == 1)
    }

    @Test func theVersionsHaveTheirCrashFreeUsers() async throws {
        firebase.rows = { _ in [
            row(.version(version("2.0 (20)")), events: 3, crashFree: 98.5, [row(.version(version("a build")), events: 3)]),
            // Without a number of its own.
            row(.version(version("1.9")), events: nil, [row(.version(version("1.9 (19)")), events: 4), row(.version(version("1.9 (18)")), events: 1)]),
        ] }
        #expect(try await reader.versions(of: .iOS, in: time) == [
            CrashVersion(name: "2.0 (20)", events: 3, crashFreeUsers: 98.5), CrashVersion(name: "1.9", events: 5, crashFreeUsers: nil),
        ])
        #expect(firebase.reports == [.init(name: .releaseVersions, app: .iOS, issue: nil, start: time.start, end: time.end, kinds: [.crash], limit: 5)])
    }

    /// Web apps don't have the report of the newest versions.
    @Test func aWebAppShowsTheVersionsWithTheMostEvents() async throws {
        #expect(try await reader.versions(of: .web, in: time) == [CrashVersion(name: "2.0 (20)", events: 154, crashFreeUsers: nil)])
        #expect(firebase.reports.map(\.name) == [.topVersions] && firebase.reports[0].kinds == [])
    }

    // MARK: An issue

    @Test func theLatestEventsOfAnIssueAreThoseOfTheTime() async throws {
        firebase.crashEvents = [crashEvent("e1"), crashEvent("e2")]
        #expect(try await reader.latestEvents(of: "a1", in: .iOS, time).map(\.id) == ["e1", "e2"])
        #expect(firebase.reports == [.init(name: "events", app: .iOS, issue: "a1", start: time.start, end: time.end, kinds: [], limit: 10)])
    }

    @Test(arguments: [
        (CrashSplit.versions, Firebase.AppID.iOS, Firebase.CrashReport.Name.topVersions), (.devices, .iOS, .topAppleDevices),
        (.devices, .android, .topAndroidDevices), (.devices, .web, .topBrowsers), (.systems, .android, .topOperatingSystems),
    ])
    func eachPlatformHasItsOwnReports(_ split: CrashSplit, _ app: Firebase.AppID, _ name: Firebase.CrashReport.Name) async throws {
        _ = try await reader.shares(split, of: "a1", in: app, time)
        #expect(firebase.reports == [.init(name: name, app: app, issue: "a1", start: time.start, end: time.end, kinds: [], limit: 100)])
    }

    @Test func theFiveLargestSharesShowAndTheSameNameCountsOnce() async throws {
        firebase.rows = { _ in [
            row(.device(device("Apple (iPhone17,1)", "iPhone 16 Pro")), events: 4), row(.device(device("Apple (iPhone17,9)")), events: 7),
            row(.device(device("Apple (iPhone17,2)", "iPhone 16 Pro")), events: 5),
            row(.device(device("d")), events: 3), row(.device(device("c")), events: 2), row(.device(device("b")), events: 1), row(.device(device("a")), events: 1),
        ] }
        #expect(try await reader.shares(.devices, of: "a1", in: .iOS, time) == [
            CrashShare(name: "iPhone 16 Pro", events: 9), CrashShare(name: "Apple (iPhone17,9)", events: 7), CrashShare(name: "d", events: 3),
            CrashShare(name: "c", events: 2), CrashShare(name: "a", events: 1),
        ])
    }

    /// Google can group the systems, such as by the size of the device.
    @Test func theVersionsOfASystemCountAndNotTheirGroup() async throws {
        firebase.rows = { _ in [
            row(.operatingSystem(system(nil, nil, type: "mobile")), events: 9, [
                row(.operatingSystem(system("iOS", "19.2")), events: 6), row(.operatingSystem(system("iOS", "18.6")), events: 3),
            ]),
            row(.operatingSystem(system(nil, nil, type: "tablet")), events: 2),
        ] }
        #expect(try await reader.shares(.systems, of: "a1", in: .iOS, time) == [
            CrashShare(name: "iOS 19.2", events: 6), CrashShare(name: "iOS 18.6", events: 3), CrashShare(name: "Tablet", events: 2),
        ])
    }

    @Test func aBrowserIsTheDeviceOfAWebApp() async throws {
        firebase.rows = { _ in [row(.browser("Chrome (143)"), events: 6), row(.browser(""), events: 1)] }
        #expect(try await reader.shares(.devices, of: "a1", in: .web, time) == [CrashShare(name: "Chrome (143)", events: 6), CrashShare(name: "Unknown", events: 1)])
    }
}

func crashEvent(_ id: String, _ date: String = "2026-12-24T09:00:00Z", traces: [Firebase.CrashEvent.StackTrace] = []) -> Firebase.CrashEvent {
    Firebase.CrashEvent(
        id: id, date: at(date), issue: "a1", variant: nil, version: version("2.0 (20)"), device: device("Apple (iPhone17,1)", "iPhone 16 Pro"),
        operatingSystem: system("iOS", "19.2"), memory: nil, storage: nil, user: nil, customKeys: [:], logs: [], breadcrumbs: [], stackTraces: traces,
        blamedFrame: nil
    )
}
