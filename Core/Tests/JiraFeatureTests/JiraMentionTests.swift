import Foundation
import JiraWrapper
import Testing
import TestSupport
@testable import JiraFeature

@Suite struct JiraMentionTests {
    /// What mentions Sam on a work item, not older than 30 days.
    private func mention(_ comments: [Tracker.Comment], on item: Tracker.WorkItem = workItem()) -> JiraMention? {
        JiraMention(item, comments, of: "sam-1", since: at("2026-11-24T12:00:00Z"))
    }

    // MARK: What mentions a person

    @Test func theAccountIDCountsAndNotTheName() {
        let namesake = jiraUser("sam-2", "Sam Reed")
        #expect(mention([jiraComment("1", "2026-12-24T10:00:00Z", mentions: [namesake], "@Sam Reed look")]) == nil)
        #expect(mention([jiraComment("1", "2026-12-24T10:00:00Z", mentions: [namesake, .sam])])?.comments.count == 1)
    }

    @Test func severalInOneWorkItemAreOneRow() throws {
        let row = try #require(mention([
            jiraComment("1", by: .ann, "2026-12-22T10:00:00Z", mentions: [.sam]), jiraComment("2", by: .ben, "2026-12-23T10:00:00Z"),
            jiraComment("3", by: .ben, "2026-12-24T10:00:00Z", mentions: [.ann, .sam]),
        ]))
        #expect(row.id == "TEAM-431" && row.comments.map(\.id) == ["1", "3"] && row.newest.id == "3")
        #expect(row.url.absoluteString == "https://mysite.atlassian.net/browse/TEAM-431?focusedCommentId=3")
    }

    @Test func theDateCountsWhenItWasWritten() {
        #expect(mention([jiraComment("1", "2026-11-20T10:00:00Z", edited: "2026-12-24T10:00:00Z", mentions: [.sam])]) == nil)
        #expect(mention([jiraComment("1", "2026-11-24T12:00:00Z", mentions: [.sam])]) != nil)
    }

    @Test func theNewestRowComesFirst() {
        let rows = [
            mention([jiraComment("1", "2026-12-20T10:00:00Z", mentions: [.sam]), jiraComment("2", "2026-12-21T10:00:00Z", mentions: [.sam])], on: workItem("TEAM-1")),
            mention([jiraComment("3", "2026-12-24T10:00:00Z", mentions: [.sam])], on: workItem("TEAM-10")),
            mention([jiraComment("4", "2026-12-22T10:00:00Z", mentions: [.sam])], on: workItem("TEAM-3")),
            // At the same second, the key decides, so that rows never jump.
            mention([jiraComment("5", "2026-12-24T10:00:00Z", mentions: [.sam])], on: workItem("TEAM-9")),
        ].compactMap { $0 }
        #expect(rows.newestFirst.map(\.id) == ["TEAM-9", "TEAM-10", "TEAM-3", "TEAM-1"])
    }

    // MARK: What is new

    /// Tug first read this login at 12:00.
    private let marks = MentionMarks(since: at("2026-12-24T12:00:00Z"))

    /// Ann mentions Sam, and Sam may write something too.
    private func mention(at time: String, samWrites: String? = nil) throws -> JiraMention {
        let answer = samWrites.map { [jiraComment("2", by: .sam, $0)] } ?? []
        return try #require(mention(([jiraComment("1", by: .ann, time, mentions: [.sam])] + answer).sorted { $0.createdAt < $1.createdAt }))
    }

    @Test func onlyWhatComesLaterIsNew() throws {
        #expect(!marks.isNew(try mention(at: "2026-12-24T11:59:00Z")))
        #expect(marks.isNew(try mention(at: "2026-12-24T12:01:00Z")))
    }

    @Test func anAnswerReadsIt() throws {
        #expect(!marks.isNew(try mention(at: "2026-12-24T13:00:00Z", samWrites: "2026-12-24T13:30:00Z")))
        #expect(marks.isNew(try mention(at: "2026-12-24T13:00:00Z", samWrites: "2026-12-24T12:30:00Z")))
        let toMyself = try #require(mention([jiraComment("1", by: .sam, "2026-12-24T13:00:00Z", mentions: [.sam])]))
        #expect(!marks.isNew(toMyself))
    }

    @Test func aMarkByHandCountsUntilAnAnswer() throws {
        var marks = marks
        let new = try mention(at: "2026-12-24T13:00:00Z")
        marks.set(isRead: true, new, at: at("2026-12-24T14:00:00Z"))
        #expect(!marks.isNew(new))

        marks.set(isRead: false, new, at: at("2026-12-24T14:00:00Z"))
        #expect(marks.isNew(new))
        #expect(marks.isNew(try mention(at: "2026-12-24T13:00:00Z", samWrites: "2026-12-24T13:30:00Z")))
        #expect(!marks.isNew(try mention(at: "2026-12-24T13:00:00Z", samWrites: "2026-12-24T14:30:00Z")))
    }

    @Test func whatWasThereWhenItWasOpenedIsRead() throws {
        var marks = marks
        let new = try mention(at: "2026-12-24T13:00:00Z")
        marks.open("TEAM-412", at: at("2026-12-24T14:00:00Z"))
        marks.open("TEAM-431", at: at("2026-12-24T12:59:00Z"))
        #expect(marks.isNew(new))
        marks.open("TEAM-431", at: at("2026-12-24T14:00:00Z"))
        #expect(try !marks.isNew(new) && marks.isNew(mention(at: "2026-12-24T14:01:00Z")))
        // By hand it can still be new again, until it is opened once more.
        marks.set(isRead: false, new, at: at("2026-12-24T15:00:00Z"))
        #expect(marks.isNew(new))
        marks.open("TEAM-431", at: at("2026-12-24T16:00:00Z"))
        #expect(!marks.isNew(new))
    }

    @Test func oneNewCommentMakesTheRowNew() throws {
        var marks = marks
        let first = jiraComment("1", "2026-12-24T13:00:00Z", mentions: [.sam]), second = jiraComment("2", "2026-12-24T15:00:00Z", mentions: [.sam])
        marks.set(isRead: true, try #require(mention([first])), at: at("2026-12-24T14:00:00Z"))
        #expect(marks.isNew(try #require(mention([first, second]))))
    }

    @Test func marksGoWhenTheirMentionsCanNoLongerShow() throws {
        var marks = marks
        marks.set(isRead: true, try #require(mention([jiraComment("1", "2026-12-24T13:00:00Z", mentions: [.sam])])), at: at("2026-12-24T14:00:00Z"))
        marks.set(isRead: true, try #require(mention([jiraComment("2", "2026-12-24T13:00:00Z", mentions: [.sam])])), at: at("2026-12-26T14:00:00Z"))
        marks.open("TEAM-1", at: at("2026-12-24T14:00:00Z"))
        marks.open("TEAM-2", at: at("2026-12-26T14:00:00Z"))
        marks.forget(before: at("2026-12-25T00:00:00Z"))
        #expect(marks.marks.keys.sorted() == ["2"] && marks.openedAt.keys.sorted() == ["TEAM-2"])
    }
}
