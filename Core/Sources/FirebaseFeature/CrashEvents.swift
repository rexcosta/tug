import Foundation

/// A log of the app, or a breadcrumb: something that Google Analytics saw in the same session.
public struct CrashMoment: Equatable, Sendable {
    public let date: Date
    public let text: String
    public let isBreadcrumb: Bool
}

extension Firebase.CrashEvent {
    /// The ones that say what went wrong: the exceptions and errors, and the thread that crashed. All of them, when none is marked.
    public var mainTraces: [StackTrace] {
        let main = stackTraces.filter(\.isMain)
        return main.isEmpty ? stackTraces : main
    }

    /// The threads that only ran at that moment.
    public var otherTraces: [StackTrace] {
        stackTraces.contains(where: \.isMain) ? stackTraces.filter { !$0.isMain } : []
    }

    /// What happened before, the oldest first.
    public var moments: [CrashMoment] {
        let logs = logs.map { CrashMoment(date: $0.date, text: $0.message, isBreadcrumb: false) }
        let breadcrumbs = breadcrumbs.map { breadcrumb in
            let parameters = breadcrumb.parameters.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ")
            return CrashMoment(
                date: breadcrumb.date, text: parameters.isEmpty ? breadcrumb.title : "\(breadcrumb.title) (\(parameters))", isBreadcrumb: true
            )
        }
        return (logs + breadcrumbs).sorted { $0.date < $1.date }
    }

    /// The main traces as text, for an issue or a chat.
    public var stackTraceText: String {
        let place = [version?.title, device?.title, operatingSystem?.title, date.formatted(.iso8601)].compactMap(\.self).joined(separator: ", ")
        return ([place] + mainTraces.map(\.text)).joined(separator: "\n\n")
    }
}

extension Firebase.CrashEvent.StackTrace {
    fileprivate var isMain: Bool { source != .thread || isCrashed || isBlamed }

    public var heading: String {
        if let title = title ?? name { return title }
        return switch source {
        case .thread: "Thread"
        case .exception: "Exception"
        case .error: "Error"
        }
    }

    /// What the system or the exception says about it.
    public var reasons: [String] { [subtitle, message == subtitle ? nil : message].compactMap(\.self) }

    fileprivate var text: String {
        let lines = frames.enumerated().map { index, frame in
            let symbol = [frame.title, frame.place.map { "(\($0))" }].compactMap(\.self).joined(separator: " ")
            return ([String(index)] + [frame.library, symbol].compactMap(\.self)).joined(separator: "  ")
        }
        return ([heading] + reasons + lines).joined(separator: "\n")
    }
}

extension Firebase.CrashEvent.Frame {
    /// The function. Without the symbols of the build, Crashlytics doesn't know it.
    public var title: String { symbol ?? "(no symbol)" }

    /// "Cart.swift:128". Google gives line 0 for code that the compiler wrote.
    public var place: String? {
        guard let file else { return nil }
        guard let line, line > 0 else { return file }
        return "\(file):\(line)"
    }
}
