import Foundation
import Observation
import Shared

/// Shows reminders when they are due, also while the app is closed: macOS notifications in
/// the app, a stub in tests.
protocol ReminderScheduler: Sendable {
    /// Asks the person the first time, and then gives their answer.
    func requestPermission() async -> Bool
    func schedule(_ reminder: Reminder) async throws
    /// Takes back reminders, whether they wait or already show.
    func cancel(_ ids: Set<Reminder.ID>) async
    /// The reminders that wait.
    func pending() async -> Set<Reminder.ID>
}

/// The person's reminders: those to come, one at most for each PR or repository, and the
/// history of those that went off. Only its time moves a reminder from one to the other.
@MainActor @Observable
public final class ReminderStore: Reminding {
    enum Problem: Equatable, Sendable { case notAllowed, failed(String) }

    /// What the person is choosing a time of their own for.
    struct Customizing: Identifiable, Sendable {
        var subject: ReminderSubject
        /// The entry of the history that the new reminder takes the place of.
        var replacing: Reminder.ID?

        var id: ReminderSubject.ID { subject.id }

        init(_ subject: ReminderSubject, replacing: Reminder.ID? = nil) {
            self.subject = subject
            self.replacing = replacing
        }
    }

    /// What `reminders.json` holds.
    private struct File: Codable { var reminders: [Reminder] }
    private static let path = "reminders.json"
    /// Apple lets an app have this many at once. macOS drops the rest without an error.
    private static let mostAtOnce = 64
    private static let historyLength: TimeInterval = 90 * 24 * 60 * 60

    /// Why the last reminder could not be set.
    var problem: Problem?
    /// What the last reminder was about, so that the window it belongs to shows `problem`.
    private(set) var problemSubject: ReminderSubject?
    var customizing: Customizing?

    /// The earliest first.
    private var all: [Reminder]
    /// The time that `upcoming` and `history` are right for.
    private var checkedAt: Date

    @ObservationIgnored private let scheduler: any ReminderScheduler
    @ObservationIgnored private let storage: any Storage
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let showWindow: (ReminderSubject) -> Void
    @ObservationIgnored private var lastArrangement: Task<[Reminder.ID: String], Never>?
    @ObservationIgnored private var nextCheck: Task<Void, Never>?

    /// With the notifications of macOS. `showWindow` opens the window of a subject. The sheet and the messages of its reminders show only there.
    public convenience init(storage: any Storage, showWindow: @escaping (ReminderSubject) -> Void) {
        self.init(scheduler: NotificationScheduler(), storage: storage, showWindow: showWindow)
    }

    init(
        scheduler: any ReminderScheduler, storage: any Storage, now: @escaping () -> Date = Date.init,
        showWindow: @escaping (ReminderSubject) -> Void = { _ in }
    ) {
        self.scheduler = scheduler
        self.storage = storage
        self.now = now
        self.showWindow = showWindow
        checkedAt = now()
        all = storage.load(File.self, from: Self.path)?.reminders ?? []
        dropOldHistory()
    }

    // MARK: What shows

    /// The soonest first.
    var upcoming: [Reminder] { all.filter { !hasGoneOff($0) } }
    /// The newest first.
    var history: [Reminder] { all.filter(hasGoneOff).reversed() }
    var unread: [Reminder] { history.filter { !$0.isRead } }
    var unreadCount: Int { unread.count }
    /// What the person missed on any day, and then what is still to come today.
    var today: [Reminder] { unread + upcoming.filter(isToday) }

    // These two go by the last check as well. With the time of now, a reminder would be in no part of `today` between midnight and that check.
    func hasGoneOff(_ reminder: Reminder) -> Bool { reminder.isDue(at: checkedAt) }
    func isToday(_ reminder: Reminder) -> Bool { Calendar.current.isDate(reminder.dueAt, inSameDayAs: checkedAt) }

    public func upcoming(for id: ReminderSubject.ID) -> Reminder? { upcoming.first { $0.subject.id == id } }
    public func unread(for id: ReminderSubject.ID) -> Reminder? { unread.first { $0.subject.id == id } }

    // MARK: Reminders to come

    /// Sets the reminder of a PR or repository, in place of the one that is to come. With an entry
    /// of the history, the reminder also takes the place of that entry.
    func set(_ subject: ReminderSubject, at date: Date, replacing entry: Reminder.ID? = nil) async {
        problem = nil
        problemSubject = subject
        defer { if problem != nil { showWindow(subject) } }
        // macOS keeps whole seconds.
        let reminder = Reminder(subject: subject, dueAt: Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)))

        guard !reminder.isDue(at: now()) else {
            problem = .failed("That time has already passed")
            return
        }
        guard await scheduler.requestPermission() else {
            problem = .notAllowed
            return
        }

        check()
        let replaced = all.filter { $0.id == entry || $0.id == upcoming(for: subject.id)?.id }
        save(all.filter { !replaced.contains($0) } + [reminder])

        if let reason = await arrange()[reminder.id] {
            save(all.filter { $0.id != reminder.id } + replaced)
            problem = .failed(reason)
            // Makes macOS wait again for the one that was to be replaced.
            _ = await arrange()
        } else if let entry {
            await scheduler.cancel([entry])
        }
    }

    public func set(_ subject: ReminderSubject, _ preset: ReminderPreset, replacing entry: Reminder.ID? = nil) async {
        await set(subject, at: preset.date(from: now()), replacing: entry)
    }

    public func customize(_ subject: ReminderSubject, replacing entry: Reminder.ID? = nil) {
        customizing = Customizing(subject, replacing: entry)
        showWindow(subject)
    }

    /// Reminds again in an hour. The reminder may be gone when the person answers its notification.
    public func snooze(_ id: Reminder.ID) async {
        guard let reminder = all.first(where: { $0.id == id }) else { return }
        await set(reminder.subject, .in1Hour, replacing: id)
    }

    public func remove(_ id: Reminder.ID) async {
        save(all.filter { $0.id != id })
        await scheduler.cancel([id])
        _ = await arrange()
    }

    /// Removes every reminder of these subjects, to come and in the history, and takes back their
    /// notifications. For a note that was deleted.
    public func removeAll(of subjects: Set<ReminderSubject.ID>) async {
        let gone = Set(all.filter { subjects.contains($0.subject.id) }.map(\.id))
        guard !gone.isEmpty else { return }
        save(all.filter { !gone.contains($0.id) })
        await scheduler.cancel(gone)
        _ = await arrange()
    }

    // MARK: History

    /// Marks the whole history as read. Returns what was unread, so the view can still point it out.
    func enterHistory() async -> Set<Reminder.ID> {
        check()
        let new = Set(unread.map(\.id))
        await markRead(new)
        return new
    }

    public func setRead(_ isRead: Bool, _ id: Reminder.ID) async {
        if isRead {
            await markRead([id])
        } else {
            mark([id], isRead: false)
        }
    }

    func clearHistory() async {
        check()
        let gone = Set(history.map(\.id))
        save(all.filter { !gone.contains($0.id) })
        await scheduler.cancel(gone)
    }

    /// What the person has seen here need not stay in Notification Center.
    private func markRead(_ ids: Set<Reminder.ID>) async {
        guard !ids.isEmpty else { return }
        mark(ids, isRead: true)
        await scheduler.cancel(ids)
    }

    private func mark(_ ids: Set<Reminder.ID>, isRead: Bool) {
        save(all.map { reminder in
            var reminder = reminder
            if ids.contains(reminder.id) { reminder.isRead = isRead }
            return reminder
        })
    }

    @discardableResult
    private func dropOldHistory() -> Set<Reminder.ID> {
        let oldest = checkedAt.addingTimeInterval(-Self.historyLength)
        let dropped = Set(all.filter { $0.dueAt < oldest }.map(\.id))
        if !dropped.isEmpty { save(all.filter { !dropped.contains($0.id) }) }
        return dropped
    }

    private func save(_ reminders: [Reminder]) {
        all = reminders.sorted { ($0.dueAt, $0.id) < ($1.dueAt, $1.id) }
        storage.save(File(reminders: all), to: Self.path)
    }

    // MARK: Time

    private func check() {
        checkedAt = now()
    }

    /// Moves what went off to the history, and makes macOS wait for the soonest reminders and no
    /// others. Those that went off make room for later ones, so this must also run when nothing was changed.
    public func sync() async {
        check()
        let dropped = dropOldHistory()
        if !dropped.isEmpty { await scheduler.cancel(dropped) }
        _ = await arrange()
    }

    /// Syncs now and then at every interval, until the task is cancelled.
    public func keepSynced(every interval: Duration = .seconds(300)) async {
        while !Task.isCancelled {
            await sync()
            try? await Task.sleep(for: interval)
        }
    }

    /// Returns why a reminder could not be scheduled, by its ID. One call at a time: each starts
    /// from what the one before it left, and from the reminders as they are then.
    private func arrange() async -> [Reminder.ID: String] {
        let task = Task { [lastArrangement] in
            _ = await lastArrangement?.value
            let pending = await scheduler.pending()
            check()
            let wanted = upcoming.prefix(Self.mostAtOnce)
            var failures: [Reminder.ID: String] = [:]

            // One that is just due can still wait for macOS to show it.
            let unwanted = pending.subtracting(wanted.map(\.id)).subtracting(history.map(\.id))
            if !unwanted.isEmpty { await scheduler.cancel(unwanted) }
            for reminder in wanted where !pending.contains(reminder.id) {
                do {
                    try await scheduler.schedule(reminder)
                } catch {
                    failures[reminder.id] = error.localizedDescription
                }
            }

            return failures
        }
        lastArrangement = task
        let failures = await task.value
        checkAgainAtNextReminder()
        return failures
    }

    /// The history and its count change at the moment a reminder goes off, not at the next sync.
    private func checkAgainAtNextReminder() {
        nextCheck?.cancel()
        guard let next = upcoming.first else { return }
        let delay = max(0, next.dueAt.timeIntervalSince(now()))

        nextCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { await self?.sync() }
        }
    }
}
