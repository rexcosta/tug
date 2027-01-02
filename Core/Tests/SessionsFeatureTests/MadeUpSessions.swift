import Foundation
import Testing
@testable import SessionsFeature

/// The home folder of the made-up Mac.
let home = "/Users/me"

/// One session as Claude Code writes it: the three fields that are always there, and then `fields`, such as `"pid":900`.
func entry(_ fields: String = "", folder: String = "/Users/me/Projects/app-ios", kind: String = "interactive", startedAt: Int = 1_798_880_000_000) -> String {
    let always = #""cwd":"\#(folder)","kind":"\#(kind)","startedAt":\#(startedAt)"#
    return "{\(fields.isEmpty ? always : "\(always),\(fields)")}"
}

/// The whole answer.
func answer(_ entries: String...) -> Data { Data("[\(entries.joined(separator: ","))]".utf8) }

/// One session, read from such an entry.
func session(_ fields: String, folder: String = "/Users/me/Projects/app-ios", startedAt: Int = 1_798_880_000_000) throws -> ClaudeSession {
    try #require(try sessions(in: answer(entry(fields, folder: folder, startedAt: startedAt)), home: home).first)
}
