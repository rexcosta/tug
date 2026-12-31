import Testing
import Shared
import TestSupport
@testable import ActionsFeature

@Suite struct PromptTests {
    @Test func eachVariableIsFilledIn() {
        let values: [Variable: String] = [.owner: "your-org", .repo: "app-ios", .repoURL: "https://a.b"]
        #expect(Prompt.fill("{owner}/{repo} at {repo_url}", kind: .repository, values: values)
            == "your-org/app-ios at https://a.b")
    }

    @Test func aVariableWithoutAValueIsEmpty() { #expect(Prompt.fill("[{file}][{line}]", kind: .comment, values: [:]) == "[][]") }

    @Test func otherTextInBracesStays() {
        #expect(Prompt.fill(#"{ "a": 1 } {reop} {comment} {0} {repo}"#, kind: .branch, values: [.repo: "app-ios", .comment: "x"])
            == #"{ "a": 1 } {reop} {comment} {0} app-ios"#)
    }

    @Test func aValueIsNeverFilledInAgain() {
        #expect(Prompt.fill("{comment}", kind: .comment, values: [.comment: "Run {repo} and {comments}", .repo: "app-ios"])
            == "Run {repo} and {comments}")
        #expect(Prompt.fill("{jira_description}", kind: .jira, values: [.jiraDescription: "{jira_title}", .jiraTitle: "x"]) == "{jira_title}")
        #expect(Prompt.fill("{event_title}", kind: .event, values: [.eventTitle: "{event_notes}", .eventNotes: "x"]) == "{event_notes}")
    }

    @Test func theEditorWarnsOnceAboutEachProblem() {
        let warnings = Prompt.warnings(in: "{reop} {comment} {reop} {repo} {0} { x }", kind: .branch)
        #expect(warnings == [.unknown("reop"), .otherKind(.comment, .branch)])
        #expect(warnings.map(\.message) == ["{reop} is not a variable.", "{comment} is not available in branch actions."])
        #expect(Prompt.warnings(in: "{repo}", kind: .news).map(\.message) == ["{repo} is not available in news actions."])
        #expect(Prompt.warnings(in: "{event_time} {news_url}", kind: .event).map(\.message) == ["{news_url} is not available in event actions."])
        #expect(Prompt.warnings(in: "{repo} {jira_key}", kind: .jira).map(\.message) == ["{repo} is not available in Jira actions."])
    }

    @Test func aPromptKnowsItsVariables() {
        #expect(Prompt.variables(in: "Read {comments} of {repo} first, {reop} and {repo}") == [.comments, .repo])
        #expect(Prompt.variables(in: "Read { comment } first").isEmpty)
    }
}
