import Foundation

/// A name that is not in `taken`, with case ignored as the Mac's disk ignores it: "crash.png", then
/// "crash 2.png", "crash 3.png" and so on.
public func uniqueFileName(_ name: String, taken: Set<String>) -> String {
    let taken = Set(taken.map { $0.lowercased() })
    guard taken.contains(name.lowercased()) else { return name }

    let base = (name as NSString).deletingPathExtension
    let pathExtension = (name as NSString).pathExtension
    var number = 2
    while true {
        let candidate = pathExtension.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(pathExtension)"
        if !taken.contains(candidate.lowercased()) { return candidate }
        number += 1
    }
}

/// A title made safe as the name of a file or folder: "/" and ":" become "-", the spaces at its ends and
/// its leading dots go, and at most 100 characters stay. "New Note" when nothing is left.
public func fileSafeName(_ title: String) -> String {
    var name = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    name = String(name.drop { $0 == "." })
    name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    name = String(name.prefix(100))
    return name.isEmpty ? "New Note" : name
}
