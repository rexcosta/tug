import Foundation

/// The script that Terminal runs for an action: it goes to the repository's folder and starts
/// Claude Code with the prompt. The prompt never goes into the script, only into a file next to
/// it, so that no text of a comment can break the command or run as code.
public enum TerminalScript {
    /// Where each run gets a folder of its own, until its script deletes it.
    public static let parent = FileManager.default.temporaryDirectory.appending(path: "Tug Actions", directoryHint: .isDirectory)

    static let promptFile = "prompt.txt"
    static let scriptFile = "run.command"

    /// Writes the prompt and the script into a new folder in `parent`, readable by the person
    /// only, and returns the script.
    public static func write(prompt: String, folder: URL, claude: String, in parent: URL) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        let runFolder = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try fileManager.createDirectory(at: runFolder, withIntermediateDirectories: false)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: runFolder.path)

        let promptURL = runFolder.appending(path: promptFile)
        try Data(prompt.utf8).write(to: promptURL)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: promptURL.path)

        let scriptURL = runFolder.appending(path: scriptFile)
        try Data(text(folder: folder.path, runFolder: runFolder.path, claude: claude).utf8).write(to: scriptURL)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

        return scriptURL
    }

    /// Deletes the run folders that Terminal never ran, such as after a crash.
    public static func removeOld(in parent: URL, before date: Date) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isDirectoryKey]
        let fileManager = FileManager.default
        guard let folders = try? fileManager.contentsOfDirectory(at: parent, includingPropertiesForKeys: Array(keys)) else { return }

        for folder in folders {
            let values = try? folder.resourceValues(forKeys: keys)
            guard values?.isDirectory == true, let changed = values?.contentModificationDate, changed < date else { continue }
            try? fileManager.removeItem(at: folder)
        }
    }

    /// Clears the screen, goes to the folder, reads the prompt and deletes its own folder, then
    /// starts Claude. When Claude exits, the person's shell stays open in the folder.
    static func text(folder: String, runFolder: String, claude: String) -> String {
        """
        #!/bin/sh
        clear
        cd \(quoted(folder)) || { echo \(quoted("Can't open \(folder)")); exit 1; }
        prompt=$(cat \(quoted("\(runFolder)/\(promptFile)")))
        rm -rf \(quoted(runFolder))
        \(quoted(claude)) -- "$prompt"
        exec "${SHELL:-/bin/zsh}" -l

        """
    }

    /// The text in single quotes for `sh`, each `'` in it written as `'\''`.
    static func quoted(_ text: String) -> String {
        "'" + text.replacing("'", with: #"'\''"#) + "'"
    }
}
