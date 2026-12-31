import Foundation
import Testing

/// macOS has no access that only reads. So this test keeps Tug from writing: nothing here changes an event or a calendar.
@Suite struct EventKitTests {
    @Test func onlyOneFileKnowsEventKit() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources").standardizedFileURL
        let files = try FileManager.default.subpathsOfDirectory(atPath: sources.path).filter { $0.hasSuffix(".swift") }
        let texts = try files.map { ($0, try String(contentsOf: sources.appending(path: $0), encoding: .utf8)) }
        #expect(texts.filter { $0.1.contains("import EventKit") }.map(\.0) == ["CalendarFeature/EventKitCalendar.swift"])

        let code = texts.filter { $0.0 == "CalendarFeature/EventKitCalendar.swift" }.map(\.1).joined()
        let writing = [".save(", ".remove(", ".commit(", ".saveCalendar(", ".removeCalendar(", ".requestWriteOnlyAccess", "EKEvent(", "EKCalendar("]
        #expect(writing.filter { code.contains($0) } == [])
    }
}
