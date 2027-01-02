import Foundation
import Testing
@testable import SessionsFeature

/// One line as the script writes it.
private func line(_ fields: String, at: Int = 1_798_897_581) -> String { #"{"at":\#(at),\#(fields)}"# }

private let prompt = line(#""event":"UserPromptSubmit""#)

/// A step of the tool, and a question whether it may run.
private func tool(_ fields: String) -> String { line(#""event":"PreToolUse",\#(fields)"#) }
private func question(_ fields: String) -> String { line(#""event":"PermissionRequest",\#(fields)"#) }

private func steps(_ lines: String..., isCut: Bool = false) -> Steps { Steps(lines.map { "\($0)\n" }.joined(), isCut: isCut) }

/// What the plugin notes, and what Tug makes of it.
@Suite struct StepTests {
    // MARK: One step

    @Test(arguments: [
        (#""event":"UserPromptSubmit""#, "Thinking"),
        (#""event":"PreToolUse","tool":"Bash","text":"Run the\ntests""#, "Run the tests"),
        (#""event":"PreToolUse","tool":"Bash","program":"git""#, "Running git"), (#""event":"PreToolUse","tool":"Bash""#, "Running a command"),
        (#""event":"PreToolUse","tool":"Edit","file":"Login View.swift""#, "Editing Login View.swift"),
        (#""event":"PreToolUse","tool":"Write","file":"a.md""#, "Editing a.md"), (#""event":"PreToolUse","tool":"NotebookEdit","file":"b.ipynb""#, "Editing b.ipynb"),
        (#""event":"PreToolUse","tool":"Edit""#, "Editing a file"), (#""event":"PreToolUse","tool":"Read","file":"a.md""#, "Reading a.md"),
        (#""event":"PreToolUse","tool":"Read""#, "Reading a file"), (#""event":"PreToolUse","tool":"Grep""#, "Searching the code"),
        (#""event":"PreToolUse","tool":"Glob""#, "Searching the code"), (#""event":"PreToolUse","tool":"WebSearch""#, "Looking things up online"),
        (#""event":"PreToolUse","tool":"WebFetch""#, "Looking things up online"),
        (#""event":"PreToolUse","tool":"Agent","text":"Find the login code""#, "Subagent: Find the login code"), (#""event":"PreToolUse","tool":"Task""#, "Subagent"),
        (#""event":"PreToolUse","tool":"AskUserQuestion""#, "Asking you something"), (#""event":"PreToolUse","tool":"ExitPlanMode""#, "Showing you its plan"),
        (#""event":"PreToolUse","tool":"mcp__github__search""#, "Using github"), (#""event":"PreToolUse","tool":"mcp__""#, "Using mcp__"),
        (#""event":"PreToolUse","tool":"mcp____search""#, "Using mcp____search"), (#""event":"PreToolUse","tool":"made__up__tool""#, "Using made__up__tool"),
        (#""event":"PreToolUse","tool":"Skill""#, "Using Skill"), (#""event":"PreToolUse""#, "Using a tool"),
    ])
    func theWords(fields: String, words: String) throws {
        let step = try #require(Step(line: line(fields)))
        #expect(step.words == words && step.at == Date(timeIntervalSince1970: 1_798_897_581) && step.agent == nil)
    }

    @Test(arguments: [
        "", "{", "7", #"{"event":"UserPromptSubmit"}"#, #"{"at":"now","event":"UserPromptSubmit"}"#, #"{"at":1798897581}"#, #"{"at":1798897581,"event":"Stop"}"#,
    ])
    func aLineThatIsNoStepIsLeftOut(text: String) { #expect(Step(line: text) == nil) }

    @Test func aStepOfASubagentHasItsName() throws {
        #expect(try #require(Step(line: tool(#""tool":"Grep","agent":"Explore""#))).agent == "Explore")
    }

    /// Claude writes these texts, and a file can have any name.
    @Test func aLongTextStaysOneLine() throws {
        let long = String(repeating: "a", count: 5_000)
        for fields in [#""tool":"Bash","text":"\#(long)""#, #""tool":"Agent","text":"\#(long)""#, #""tool":"Edit","file":"\#(long)""#, #""tool":"\#(long)""#] {
            let step = try #require(Step(line: tool(#"\#(fields),"agent":"\#(long)""#)))
            #expect(step.words.count <= 140 && step.agent?.count == 120, "\(fields.prefix(30))")
        }
        #expect(try #require(Step(line: tool(#""tool":"Edit","file":"a\nb.md""#))).words == "Editing a b.md")
    }

    // MARK: All of them

    @Test func theNewestComesFirst() {
        let all = steps(prompt, tool(#""tool":"Read","file":"a.md""#), tool(#""tool":"Edit","file":"b.md""#))
        #expect(all.latest.map(\.words) == ["Editing b.md", "Reading a.md", "Thinking"] && all.current == "Editing b.md" && all.question == nil)
        let many = Steps((1...50).map { tool(#""tool":"Read","file":"\#($0).md""#) + "\n" }.joined(), isCut: false)
        #expect(many.latest.count == 20 && many.latest.first?.words == "Reading 50.md" && many.latest.last?.words == "Reading 31.md")
    }

    @Test func aNewPromptStartsAgain() { #expect(steps(tool(#""tool":"Grep""#), prompt).current == "Thinking") }

    /// The first line is then the end of one, and could look like a whole one.
    @Test func aCutFileStartsWithAWholeLine() {
        let (first, second) = (tool(#""tool":"Grep""#), tool(#""tool":"Read","file":"a.md""#))
        #expect(steps(first, second, isCut: true).latest.map(\.words) == ["Reading a.md"])
        #expect(steps(first, second).latest.count == 2)
        #expect(steps(isCut: true) == steps())
    }

    /// The row says what the session itself does.
    @Test func aLongSubagentDoesNotHideTheStepOfItsSession() {
        let start = tool(#""tool":"Agent","text":"Find the login code""#)
        let own = (1...400).map { tool(#""tool":"Read","file":"LoginViewController\#($0).swift","agent":"Explore""#) + "\n" }.joined()
        // Its question comes first when Tug reads from the end, and that isn't enough yet.
        let text = "\(start)\n\(question(#""tool":"Bash","text":"Run the tests","agent":"Explore""#))\n\(own)", all = Steps(text, isCut: false)
        #expect(all.current == "Subagent: Find the login code" && all.question == "Run the tests" && all.latest.allSatisfy { $0.agent == "Explore" })
        #expect(text.utf8.count < Steps.length)
    }

    // MARK: What waits for an OK

    @Test func theQuestion() {
        let (test, push) = (#""tool":"Bash","text":"Run the tests""#, #""tool":"Bash","text":"Push the branch""#)
        #expect(steps(prompt, tool(test), question(test)).question == "Run the tests")
        // Claude starts several steps at once, and the last one isn't the one that waits.
        #expect(steps(prompt, tool(test), tool(push), question(test), tool(#""tool":"Read""#)).question == "Run the tests")
        #expect(steps(prompt, question(test), question(push)).question == "Push the branch")
        #expect(steps(prompt, question(#""tool":"Bash","text":"Push the branch","agent":"Explore""#)).question == "Push the branch")
        #expect(steps(prompt, question(test), prompt, tool(push)).question == nil)
        // The others go on while it waits.
        let others = (1...30).map { _ in tool(#""tool":"Grep""#) + "\n" }.joined()
        #expect(Steps("\(prompt)\n\(question(test))\n\(others)", isCut: false).question == "Run the tests")
        // It isn't a step of its own: the step is there already.
        let all = steps(prompt, tool(test), question(test))
        #expect(all.latest.map(\.words) == ["Run the tests", "Thinking"] && all.current == "Run the tests")
    }
}
