import Foundation

/// Keeps every pause until the test ends it, or its task is cancelled.
@MainActor public final class Pauses {
    /// Those of these lengths are over at once.
    public var skipped: Set<Duration> = []
    private var open: [(id: Int, length: Duration, end: CheckedContinuation<Void, Never>)] = []
    private var count = 0
    /// Those that go on now.
    public var lengths: [Duration] { open.map(\.length) }

    public init() {}

    public func wait(_ length: Duration) async {
        guard !skipped.contains(length) else { return }
        count += 1
        let id = count
        await withTaskCancellationHandler {
            await withCheckedContinuation { if Task.isCancelled { $0.resume() } else { open.append((id, length, $0)) } }
        } onCancel: {
            Task { @MainActor in self.end { $0 == id } }
        }
    }

    /// Ends all pauses of this length.
    public func end(_ length: Duration) { end { id in open.contains { $0.id == id && $0.length == length } } }

    private func end(where isOver: (Int) -> Bool) {
        let over = open.filter { isOver($0.id) }
        open.removeAll { pause in over.contains { $0.id == pause.id } }
        for pause in over { pause.end.resume() }
    }
}
