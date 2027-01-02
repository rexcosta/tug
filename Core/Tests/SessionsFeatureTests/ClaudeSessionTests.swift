import Foundation
import Testing
import TestSupport
@testable import SessionsFeature

/// What Claude Code writes, and what Tug makes of it.
@Suite struct ClaudeSessionTests {
    typealias Group = ClaudeSession.Group

    // MARK: Which group, and the words

    @Test(arguments: [
        (#""status":"waiting","waitingFor":"permission prompt""#, Group.needsYou, "Needs your OK"),
        (#""status":"waiting","waitingFor":"worker request""#, .needsYou, "Needs your OK"),
        (#""status":"waiting","waitingFor":"input needed""#, .needsYou, "Has a question for you"),
        (#""status":"waiting","waitingFor":"sandbox request""#, .needsYou, "Needs your OK to use the network"),
        (#""status":"waiting","waitingFor":"dialog open""#, .needsYou, "Has a dialog open"),
        (#""status":"waiting","waitingFor":"something new""#, .needsYou, "Waits for you"),
        (#""status":"waiting""#, .needsYou, "Waits for you"),
        (#""state":"blocked","status":"idle""#, .needsYou, "Waits for you"),
        (#""state":"blocked","waitingFor":"input needed""#, .needsYou, "Has a question for you"),
        (#""state":"failed","status":"busy""#, .failed, "Failed"),
        (#""status":"busy""#, .working, "Working"),
        (#""state":"working""#, .working, "Working"),
        (#""status":"idle""#, .idle, "Idle"),
        (#""status":"something new""#, .idle, "Idle"),
        (#""state":"done""#, .idle, "Idle"),
        (#""name":"x""#, .idle, "Idle"),
    ])
    func theGroupAndTheWords(fields: String, group: Group, words: String) throws {
        let found = try session(#""pid":900,"# + fields)
        #expect(found.group == group && found.words == words)
    }

    /// Only for the first one does Tug know the step that waits. A worker has notes of its own.
    @Test(arguments: [("permission prompt", true), ("worker request", false), ("sandbox request", false), ("input needed", false), ("dialog open", false)])
    func whatWaitsForAnOK(need: String, needsOK: Bool) throws {
        #expect(try session(#""pid":1,"status":"waiting","waitingFor":"\#(need)""#).needsOK == needsOK)
        #expect(try !session(#""pid":1,"status":"busy","waitingFor":"\#(need)""#).needsOK)
    }

    // MARK: Which ones show

    /// One with a process, and a background session that isn't over.
    @Test(arguments: [
        (#""pid":900,"state":"done""#, 1), (#""state":"working""#, 1), (#""state":"blocked""#, 1), (#""state":"failed""#, 1),
        (#""state":"done""#, 0), (#""state":"stopped""#, 0), (#""name":"x""#, 0),
    ])
    func onlyOpenSessionsShow(fields: String, count: Int) throws {
        #expect(try sessions(in: answer(entry(fields)), home: home).count == count)
    }

    @Test func oneBadEntryDoesNotHideTheOthers() throws {
        let data = answer("7", #"{"kind":"interactive","startedAt":1}"#, #"{"cwd":5,"pid":1}"#, #"{"cwd":"","pid":2}"#, entry(#""pid":900"#))
        #expect(try sessions(in: data, home: home).map(\.pid) == [900])
    }

    @Test func aWrongTypeCountsAsMissing() throws {
        let found = try session(#""name":5,"status":7,"sessionId":[],"id":null,"pid":900"#)
        #expect(found.title == "app-ios" && found.group == .idle && found.sessionID == nil && found.backgroundID == nil)
    }

    @Test(arguments: ["", "Hello", "{}", "null"])
    func whatIsNoListIsAFailure(text: String) {
        #expect(throws: SessionError.failed("")) { try sessions(in: Data(text.utf8), home: home) }
    }

    @Test func noSessionIsNoFailure() throws { #expect(try sessions(in: Data("[]\n".utf8), home: home).isEmpty) }

    // MARK: What a row says

    @Test(arguments: [
        ("/Users/me/Projects/app-ios", "app-ios"), ("/Users/me/Projects/app-ios/", "app-ios"), ("/Users/me", "~"), ("/", "/"),
        ("/Users/me/Projects/tug/.claude/worktrees/fix", "tug (fix)"), ("/Users/me/Projects/tug/.claude/worktrees/fix/Core", "Core"),
        ("/.claude/worktrees/fix", "fix"),
    ])
    func theProject(folder: String, name: String) { #expect(project(of: folder, home: home) == name) }

    @Test(arguments: [
        ("/Users/me/Projects/app-ios", "~/Projects/app-ios"), ("/Users/me", "~"), ("/Users/meadow/app", "/Users/meadow/app"), ("/", "/"),
    ])
    func theFolder(folder: String, text: String) throws { #expect(try session(#""pid":900"#, folder: folder).shownFolder == text) }

    @Test func aLongNameStaysOneLine() throws {
        #expect(try session(#""pid":900,"name":"Fix\nthe   login""#).title == "Fix the login")
        #expect(try session(#""pid":900,"name":"\#(String(repeating: "a", count: 5_000))""#).title.count == 120)
        #expect(try session(#""pid":900,"name":"  ""#).title == "app-ios")
        #expect(try session(#""pid":900"#).title == "app-ios")
    }

    /// Only the start, because the clock is written as on this Mac.
    @Test(arguments: [
        ("2027-01-02T10:42:00Z", "today at "), ("2027-01-01T18:03:00Z", "yesterday at "), ("2026-12-30T09:12:00Z", "30 Dec 2026 at "),
    ])
    func whenItStarted(date: String, start: String) {
        #expect(startedText(at(date), now: at("2027-01-02T12:00:00Z"), calendar: calendar(in: "UTC")).hasPrefix(start))
    }

    @Test func theStartIsInMilliseconds() throws { #expect(try session(#""pid":900"#).startedAt == at("2027-01-02T08:53:20Z")) }

    // MARK: The order

    @Test func thoseThatNeedYouComeFirst() throws {
        let data = answer(
            entry(#""pid":1,"status":"idle""#, startedAt: 9_000), entry(#""pid":2,"state":"failed""#, startedAt: 9_000),
            entry(#""pid":3,"status":"busy""#, startedAt: 1_000), entry(#""pid":4,"status":"waiting""#, startedAt: 500),
            entry(#""pid":5,"status":"busy""#, startedAt: 2_000), #"{"cwd":"/Users/me","pid":6,"status":"busy"}"#
        )
        #expect(try sessions(in: data, home: home).map(\.pid) == [4, 5, 3, 6, 2, 1])
    }

    /// Two that started at the same moment must not change places with each reading.
    @Test func theOrderDoesNotDependOnTheAnswer() throws {
        let (one, other) = (entry(#""pid":10"#), entry(#""pid":9"#))
        let order = try sessions(in: answer(one, other), home: home).map(\.pid)
        #expect(try sessions(in: answer(other, one), home: home).map(\.pid) == order)
    }

    // MARK: Which one it is

    /// `/clear` gives a session a new ID in the same process.
    @Test func clearKeepsTheRow() throws {
        let (before, after) = (try session(#""pid":900,"sessionId":"made-up-1""#), try session(#""pid":900,"sessionId":"made-up-2""#))
        #expect(before.id == after.id && before.sessionID == "made-up-1" && after.sessionID == "made-up-2")
        // A background session can go on in another process.
        #expect(try session(#""pid":900,"id":"7c5dcf5d""#).id == .background("7c5dcf5d"))
        #expect(try session(#""state":"failed","sessionId":"made-up-1""#).id == .session("made-up-1"))
    }

    @Test func theSameSessionTwiceIsOneRow() throws {
        #expect(try sessions(in: answer(entry(#""pid":900"#), entry(#""pid":900"#)), home: home).count == 1)
        // Without any ID, the folder and the start say which one it is.
        let data = answer(entry(#""state":"failed""#, startedAt: 1_000), entry(#""state":"failed""#, startedAt: 2_000))
        #expect(try sessions(in: data, home: home).count == 2)
    }
}
