import Foundation
import Testing
@testable import DashboardCore

private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "TerminalScriptTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func permissions(_ url: URL) throws -> Int {
    try (FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1
}

@Suite struct TerminalScriptTests {
    @Test func quotingKeepsQuotesAndSpaces() {
        #expect(TerminalScript.quoted("/My Code/it's") == #"'/My Code/it'\''s'"#)
    }

    @Test func theScriptHoldsPathsOnly() {
        let text = TerminalScript.text(folder: "/Users/alice/Developer/app-ios", runFolder: "/tmp/run 1", claude: "/Users/alice/.local/bin/claude")
        #expect(text == #"""
            #!/bin/sh
            clear
            cd '/Users/alice/Developer/app-ios' || { echo 'Can'\''t open /Users/alice/Developer/app-ios'; exit 1; }
            prompt=$(cat '/tmp/run 1/prompt.txt')
            rm -rf '/tmp/run 1'
            '/Users/alice/.local/bin/claude' -- "$prompt"
            exec "${SHELL:-/bin/zsh}" -l

            """#)
    }

    @Test func theFilesAreForThePersonOnlyAndThePromptIsOnlyInItsFile() throws {
        let parent = try temporaryFolder()
        let script = try TerminalScript.write(prompt: "SECRET-PROMPT", folder: URL(filePath: "/Users/alice/Developer/app-ios"), claude: "/usr/bin/true", in: parent)
        let runFolder = script.deletingLastPathComponent()
        let promptFile = runFolder.appending(path: "prompt.txt")

        #expect(script.lastPathComponent == "run.command")
        let scriptText = try String(contentsOf: script, encoding: .utf8)
        #expect(!scriptText.contains("SECRET-PROMPT"))
        #expect(try String(contentsOf: promptFile, encoding: .utf8) == "SECRET-PROMPT")
        #expect(try permissions(runFolder) == 0o700)
        #expect(try permissions(script) == 0o700)
        #expect(try permissions(promptFile) == 0o600)
    }

    @Test func claudeGetsThePromptUnchangedAsOneArgumentInTheFolder() async throws {
        let parent = try temporaryFolder()
        let repository = parent.appending(path: "My Projects/it's café")
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: true)
        let received = parent.appending(path: "received")
        let workingFolder = parent.appending(path: "working folder")
        let fakeClaude = parent.appending(path: "fake claude")
        try """
            #!/bin/sh
            printf '%s\\0' "$@" > \(TerminalScript.quoted(received.path))
            pwd > \(TerminalScript.quoted(workingFolder.path))
            """.write(to: fakeClaude, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeClaude.path)

        let prompt = "- a first line with a dash\n" + #"It's "quoted" $(whoami) `uname` \ back"# + "\nemoji ✓ café"
        let script = try TerminalScript.write(prompt: prompt, folder: repository, claude: fakeClaude.path, in: parent)
        let result = try await ProcessRunner(environment: ["SHELL": "/usr/bin/true", "TERM": "dumb"]).run("/bin/sh", [script.path], timeout: 10)

        #expect(result.exitCode == 0)
        let arguments = try String(contentsOf: received, encoding: .utf8)
            .split(separator: "\0", omittingEmptySubsequences: false).dropLast().map(String.init)
        #expect(arguments == ["--", prompt])
        let folder = try String(contentsOf: workingFolder, encoding: .utf8).trimmingCharacters(in: .newlines)
        #expect(folder.precomposedStringWithCanonicalMapping == repository.path.precomposedStringWithCanonicalMapping)
        #expect(!FileManager.default.fileExists(atPath: script.deletingLastPathComponent().path))
    }

    @Test func oldRunFoldersGoAndNewOnesStay() throws {
        let parent = try temporaryFolder()
        let old = try TerminalScript.write(prompt: "a", folder: parent, claude: "/usr/bin/true", in: parent).deletingLastPathComponent()
        let new = try TerminalScript.write(prompt: "b", folder: parent, claude: "/usr/bin/true", in: parent).deletingLastPathComponent()
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-7200)], ofItemAtPath: old.path)

        TerminalScript.removeOld(in: parent, before: .now.addingTimeInterval(-3600))
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: new.path))
    }
}
