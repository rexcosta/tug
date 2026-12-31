import Testing
@testable import Shared

@Suite struct VariableTests {
    @Test func eachKindOffersItsVariables() {
        #expect(Variable.available(for: .repository) == [.owner, .repo, .repoURL])
        #expect(Variable.available(for: .branch) == [.owner, .repo, .repoURL, .branch, .baseBranch, .prNumber, .prTitle, .prURL, .prAuthor, .comments])
        let news: [Variable] = [.newsTitle, .newsURL, .newsSource, .newsText]
        let jira: [Variable] = [.jiraKey, .jiraTitle, .jiraType, .jiraStatus, .jiraURL, .jiraDescription, .jiraComments]
        let event: [Variable] = [.eventTitle, .eventTime, .eventPlace, .eventNotes]
        #expect(Variable.available(for: .news) == news && Variable.available(for: .jira) == jira && Variable.available(for: .event) == event)
        #expect(event.map(\.token) == ["{event_title}", "{event_time}", "{event_place}", "{event_notes}"])
        #expect(Variable.available(for: .comment) == Variable.allCases.filter { !(news + jira + event).contains($0) })
        #expect(Variable.repoURL.token == "{repo_url}")
        #expect(Variable.repo.summary == "The repository’s name, such as app-ios")
    }
}
