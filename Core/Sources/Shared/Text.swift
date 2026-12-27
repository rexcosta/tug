import Foundation

extension String {
    public var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

public func oneLine(_ text: String, max: Int = 120) -> String {
    let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return line.count > max ? line.prefix(max - 1) + "…" : line
}

public func ago(_ then: Date, now: Date) -> String {
    let minutes = Int(now.timeIntervalSince(then) / 60)

    return switch minutes {
    case ..<1: "just now"
    case ..<60: "\(minutes) min ago"
    case ..<(24 * 60): "\(minutes / 60) h ago"
    case ..<(48 * 60): "yesterday"
    default: "\(minutes / (24 * 60)) days ago"
    }
}

public func clockTime(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}

public func fileSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
