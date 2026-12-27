import Foundation
import Testing
import TestSupport
@testable import FirebaseFeature

@Suite struct CrashEventTests {
    private typealias StackTrace = Firebase.CrashEvent.StackTrace
    private typealias Frame = Firebase.CrashEvent.Frame

    private func trace(
        _ source: StackTrace.Source = .thread, _ name: String? = nil, title: String? = nil, subtitle: String? = nil, message: String? = nil,
        crashed: Bool = false, blamed: Bool = false, _ frames: [Frame] = []
    ) -> StackTrace {
        StackTrace(source: source, name: name, title: title, subtitle: subtitle, message: message, isCrashed: crashed, isBlamed: blamed, frames: frames)
    }

    private func event(
        _ traces: [StackTrace] = [], logs: [Firebase.CrashEvent.Log] = [], breadcrumbs: [Firebase.CrashEvent.Breadcrumb] = [],
        version: Firebase.AppVersion? = version("2.0 (20)"), device: Firebase.Device? = device("d", "iPhone 16 Pro"),
        system: Firebase.OperatingSystem? = system("iOS", "19.2")
    ) -> Firebase.CrashEvent {
        Firebase.CrashEvent(
            id: "e1", date: at("2026-12-24T09:00:00Z"), issue: "a1", variant: nil, version: version, device: device, operatingSystem: system, memory: nil,
            storage: nil, user: nil, customKeys: [:], logs: logs, breadcrumbs: breadcrumbs, stackTraces: traces, blamedFrame: nil
        )
    }

    @Test func theCrashedThreadComesBeforeTheOthers() {
        let event = event([trace(.thread, "network"), trace(.thread, "main", crashed: true), trace(.thread, "worker")])
        #expect(event.mainTraces.map(\.name) == ["main"] && event.otherTraces.map(\.name) == ["network", "worker"])
    }

    /// An Android crash has an exception for each cause. Its main thread only waits.
    @Test func exceptionsAndReportedErrorsAreTheMainTraces() {
        let event = event([trace(.exception, "A", blamed: true), trace(.exception, "Caused by B"), trace(.thread, "main")])
        #expect(event.mainTraces.map(\.name) == ["A", "Caused by B"] && event.otherTraces.map(\.name) == ["main"])
        #expect(self.event([trace(.error, "E")]).mainTraces.count == 1)
    }

    /// An app that doesn't respond hasn't crashed, so no thread is marked as such.
    @Test func theThreadThatAnANRBlamesIsAMainTrace() {
        let event = event([trace(.thread, "worker"), trace(.thread, "main", blamed: true)])
        #expect(event.mainTraces.map(\.name) == ["main"] && event.otherTraces.map(\.name) == ["worker"])
    }

    @Test func withoutAMarkedThreadAllOfThemAreShown() {
        let event = event([trace(.thread, "a"), trace(.thread, "b")])
        #expect(event.mainTraces.count == 2 && event.otherTraces.isEmpty)
    }

    @Test func logsAndBreadcrumbsAreInTheOrderTheyHappened() {
        let event = event(
            logs: [
                .init(date: at("2026-12-24T08:59:58Z"), message: "Confirm tapped"),
                .init(date: at("2026-12-24T08:59:50Z"), message: "Open checkout"),
            ],
            breadcrumbs: [
                .init(date: at("2026-12-24T08:59:55Z"), title: "begin_checkout", parameters: ["value": "42", "currency": "EUR"]),
                .init(date: at("2026-12-24T08:59:40Z"), title: "tap", parameters: [:]),
            ]
        )
        #expect(event.moments == [
            CrashMoment(date: at("2026-12-24T08:59:40Z"), text: "tap", isBreadcrumb: true),
            CrashMoment(date: at("2026-12-24T08:59:50Z"), text: "Open checkout", isBreadcrumb: false),
            CrashMoment(date: at("2026-12-24T08:59:55Z"), text: "begin_checkout (currency: EUR, value: 42)", isBreadcrumb: true),
            CrashMoment(date: at("2026-12-24T08:59:58Z"), text: "Confirm tapped", isBreadcrumb: false),
        ])
    }

    @Test func aFrameNamesItsFileAndLineWhenItHasThem() {
        func place(_ file: String?, _ line: Int?) -> String? { Frame(symbol: "f()", file: file, line: line, library: nil, isBlamed: false).place }
        #expect(place("A.swift", 12) == "A.swift:12" && place("A.swift", nil) == "A.swift" && place("A.swift", 0) == "A.swift" && place(nil, 12) == nil)
    }

    @Test func theCopiedTraceHasWhatADeveloperNeeds() {
        let event = event([
            trace(.thread, "network", [Frame(symbol: "wait", file: nil, line: nil, library: "libsystem", isBlamed: false)]),
            trace(.thread, "main", title: "Crashed: com.apple.main-thread", subtitle: "EXC_BREAKPOINT 0x1", crashed: true, [
                Frame(symbol: "Cart.pay()", file: "Cart.swift", line: 128, library: "Harbor", isBlamed: true),
                Frame(symbol: nil, file: nil, line: nil, library: "UIKitCore", isBlamed: false),
            ]),
        ])
        #expect(event.stackTraceText == """
            2.0 (20), iPhone 16 Pro, iOS 19.2, 2026-12-24T09:00:00Z

            Crashed: com.apple.main-thread
            EXC_BREAKPOINT 0x1
            0  Harbor  Cart.pay() (Cart.swift:128)
            1  UIKitCore  (no symbol)
            """)
    }

    @Test func anExceptionIsCopiedWithItsMessage() {
        let event = event(
            [
                trace(.exception, "java.lang.IllegalStateException", message: "Not attached", [
                    Frame(symbol: "a.b", file: nil, line: nil, library: nil, isBlamed: true),
                ]),
            ],
            version: nil, device: nil, system: nil
        )
        #expect(event.stackTraceText == """
            2026-12-24T09:00:00Z

            java.lang.IllegalStateException
            Not attached
            0  a.b
            """)
    }

    @Test func aMessageThatOnlyRepeatsTheSubtitleIsLeftOut() {
        #expect(trace(.exception, subtitle: "Not attached", message: "Not attached").reasons == ["Not attached"])
        #expect(trace(.exception, subtitle: "Not attached", message: "to a context").reasons == ["Not attached", "to a context"])
        #expect(trace(.exception).reasons.isEmpty)
    }

    @Test func aTraceWithoutATitleIsNamedByItsThread() {
        #expect(trace(.thread, "main").heading == "main" && trace(.thread, "main", title: "Crashed: main").heading == "Crashed: main")
        #expect(trace(.thread).heading == "Thread" && trace(.exception).heading == "Exception" && trace(.error).heading == "Error")
    }
}
