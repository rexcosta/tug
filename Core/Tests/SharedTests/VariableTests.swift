import Testing
@testable import Shared

@Suite struct VariableTests {
    @Test func eachKindOffersItsVariables() {
        #expect(Variable.available(for: .repository) == [.owner, .repo, .repoURL])
        #expect(Variable.available(for: .branch) == [.owner, .repo, .repoURL, .branch, .baseBranch, .prNumber, .prTitle, .prURL, .prAuthor, .comments])
        let news: [Variable] = [.newsTitle, .newsURL, .newsSource, .newsText]
        let jira: [Variable] = [.jiraKey, .jiraTitle, .jiraType, .jiraStatus, .jiraURL, .jiraDescription, .jiraComments]
        #expect(Variable.available(for: .news) == news && Variable.available(for: .jira) == jira)
        #expect(Variable.available(for: .comment) == Variable.allCases.filter { !news.contains($0) && !jira.contains($0) })
        #expect(Variable.repoURL.token == "{repo_url}")
        #expect(Variable.repo.summary == "The repository’s name, such as app-ios")
    }
}
