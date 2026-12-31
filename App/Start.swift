import Observation
import StorageFeature

/// The start of Tug: it opens the folder with the person's data, and then makes the features. One that starts without its data would save over
/// it.
@MainActor @Observable
final class Start {
    let folder = DataFolder()
    let windows = WindowOpener()
    /// Nil until the folder is open.
    private(set) var features: Features?
    /// What came before that, such as a click on a notification that started Tug.
    @ObservationIgnored private var waiting: [CheckedContinuation<Features, Never>] = []

    /// Opens the folder, or takes another step to it. Does nothing once the folder is open.
    func open(with step: DataFolderView.Step = { await $0.open() }) async {
        guard features == nil, let storage = await step(folder) else { return }
        let features = Features(storage: storage, windows: windows)
        self.features = features
        for waiting in waiting { waiting.resume(returning: features) }
        waiting = []
        // Here and not in a window, because both go on while no window is open.
        async let reminders: Void = features.reminders.keepSynced()
        await features.news.keepFresh()
        await reminders
    }

    /// Returns when the folder is open.
    func whenOpen() async -> Features {
        if let features { return features }
        return await withCheckedContinuation { waiting.append($0) }
    }
}
