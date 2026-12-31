import Foundation

/// Opens Tug again once it has ended. A second Tug can't have the folder before that.
public enum Restart {
    /// For the Tug that runs now. The new one uses the same `-dataFolder`.
    public static func openAfterQuitting() throws {
        let started = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        let arguments = (started["dataFolder"] as? String).map { ["-dataFolder", URL(filePath: $0).path] } ?? []
        try open(Bundle.main.bundleURL, arguments: arguments, after: ProcessInfo.processInfo.processIdentifier)
    }

    static func open(_ app: URL, arguments: [String], after old: pid_t, with opener: URL = URL(filePath: "/usr/bin/open")) throws {
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        // The paths are arguments, and not in the command: they can have any characters.
        shell.arguments = [
            "-c", #"opener=$1; shift; while kill -0 "$0" 2>/dev/null; do sleep 0.1; done; exec "$opener" -n "$@""#, "\(old)", opener.path, app.path,
        ] + (arguments.isEmpty ? [] : ["--args"] + arguments)
        (shell.standardInput, shell.standardOutput, shell.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        try shell.run()
    }
}
