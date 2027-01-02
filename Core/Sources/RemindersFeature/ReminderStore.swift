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

/// The person's reminders: those to come, and the history of those that went off. Only its time moves a reminder from
/// one to the other. An event can have several to come, and everything else has one at most.
@MainActor @Observable
public final class ReminderStore: EventReminding {
    enum Problem: Equatable, Sendable { case notAllowed, failed(String) }

    /// What the person is choosing a time of their own for.
    struct Customizing: Identifiable, Sendable {
        var subject: ReminderSubject
        /// The entry of the history that the new reminder takes the place of.
        var replacing: Reminder.ID?
        /// Whether it is about a rule, such as "2 weeks before". Only an event can have one.
        var hasRule: Bool

        var id: ReminderSubject.ID { subject.id }

        init(_ subject: ReminderSubject, replacing: Reminder.ID? = nil, hasRule: Bool = false) {
            self.subject = subject
            self.replacing = replacing
            self.hasRule = hasRule
        }
    }

    /// What `reminders.json` holds.
    private struct File: Codable { var reminders: SavedList<Reminder> }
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
    public var all: [Reminder] { saved.readable }
    /// How many of the saved ones this Tug can't read. They don't come, and stay in the file for a newer Tug.
    var unreadableCount: Int { saved.unreadableCount }
    private var saved: SavedList<Reminder>
    /// The time that `upcoming` and `history` are right for.
    private var checkedAt: Date

    @ObservationIgnored private let scheduler: any ReminderScheduler
    @ObservationIgnored private let storage: any Storage
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private let showWindow: (ReminderSubject) -> Void
    /// Since when the events are missing that the last look at the Calendar app didn't find.
    @ObservationIgnored private var missing: [ReminderSubject.ID: Date] = [:]
    /// Those that wait in macOS with an old text.
    @ObservationIgnored private var outdated: Set<Reminder.ID> = []
    /// The time zone of those texts. Nil until Tug has looked: the Mac may have been in another one the last time, or Tug quit before macOS had
    /// the new title of a note.
    @ObservationIgnored private var zoneOfTexts: TimeZone?
    @ObservationIgnored private var lastArrangement: Task<[Reminder.ID: String], Never>?
    @ObservationIgnored private var nextCheck: Task<Void, Never>?

    /// With the notifications of macOS. `showWindow` opens the window of a subject. The sheet and the messages of its reminders show only there.
    public convenience init(storage: any Storage, showWindow: @escaping (ReminderSubject) -> Void) {
        self.init(scheduler: NotificationScheduler(), storage: storage, showWindow: showWindow)
    }

    init(
        scheduler: any ReminderScheduler, storage: any Storage, now: @escaping () -> Date = Date.init,
        calendar: @escaping () -> Calendar = { .current }, showWindow: @escaping (ReminderSubject) -> Void = { _ in }
    ) {
        self.scheduler = scheduler
        self.storage = storage
        self.now = now
        self.calendar = calendar
        self.showWindow = showWindow
        checkedAt = now()
        saved = storage.load(File.self, from: Self.path)?.reminders ?? SavedList()
        // People can change the file, and an older Tug puts those that it can't read at the end.
        saved.readable = Self.inOrder(saved.readable)
        dropOldHistory()
    }

    // MARK: What shows

    /// The soonest first. Those that have stopped are there too, until they go or their event is back.
    var upcoming: [Reminder] { all.filter { !hasGoneOff($0) } }
    /// Those that really come.
    private var waiting: [Reminder] { upcoming.filter { $0.stoppedAt == nil } }
    /// The newest first.
    var history: [Reminder] { all.filter(hasGoneOff).reversed() }
    var unread: [Reminder] { history.filter { !$0.isRead } }
    var unreadCount: Int { unread.count }
    /// What the person missed on any day, and then what is still to come today.
    var today: [Reminder] { unread + waiting.filter(isToday) }

    // These two go by the last check as well. With the time of now, a reminder would be in no part of `today` between midnight and that check.
    public func hasGoneOff(_ reminder: Reminder) -> Bool { reminder.isDue(at: checkedAt) }
    func isToday(_ reminder: Reminder) -> Bool { calendar().isDate(reminder.dueAt, inSameDayAs: checkedAt) }

    public func upcoming(for id: ReminderSubject.ID) -> Reminder? { upcoming.first { $0.subject.id == id } }
    public func unread(for id: ReminderSubject.ID) -> Reminder? { unread.first { $0.subject.id == id } }

    // MARK: Reminders to come

    /// Sets a reminder in place of the one that is to come. An event keeps its other ones. With an entry
    /// of the history, the reminder also takes the place of that entry.
    func set(_ subject: ReminderSubject, at date: Date, replacing entry: Reminder.ID? = nil) async {
        var reminder = Reminder(subject: subject, dueAt: date.inWholeSeconds)
        // One of an event is only put off: when the event moves later on, the rule counts again.
        if let rule = all.first(where: { $0.id == entry })?.rule { (reminder.rule, reminder.isOffRule) = (rule, true) }
        await put([reminder], replacing: entry)
    }

    public func date(of rule: ReminderRule, for time: EventTime) -> Date? {
        let date = rule.date(for: time, in: calendar())
        return date > now() ? date : nil
    }

    public func add(_ rules: [ReminderRule], to event: ReminderSubject, replacing entry: Reminder.ID? = nil) async {
        guard let time = event.event?.time else { return }
        await put(rules.map { Reminder(subject: event, dueAt: $0.date(for: time, in: calendar()), rule: $0) }, replacing: entry)
    }

    /// All have the same subject. Two for one moment are one, because macOS tells them apart by their ID: the last one counts.
    private func put(_ reminders: [Reminder], replacing entry: Reminder.ID?) async {
        guard let subject = reminders.first?.subject else { return }
        problem = nil
        problemSubject = subject
        defer { if problem != nil { showWindow(subject) } }

        let time = now()
        var new = Dictionary(reminders.filter { !$0.isDue(at: time) }.map { ($0.id, $0) }) { $1 }
        if reminders.contains(where: { $0.isDue(at: time) }) { problem = .failed("That time has already passed") }
        guard !new.isEmpty else { return }
        guard await scheduler.requestPermission() else {
            problem = .notAllowed
            return
        }

        // When its event is missing already, it waits for it, as those that were there before.
        if let since = missing[subject.id] { new = new.compactMapValues { $0.after(.missing, at: since, in: calendar()) } }
        check()
        let next = subject.event == nil ? upcoming(for: subject.id)?.id : nil
        let replaced = all.filter { $0.id == entry || $0.id == next || new[$0.id] != nil }
        outdated.formUnion(replaced.filter { new[$0.id] != nil && new[$0.id] != $0 }.map(\.id))
        save(all.filter { !replaced.contains($0) } + new.values)

        let failures = await arrange().filter { new[$0.key] != nil }
        if let reason = failures.values.first {
            let left = all.filter { failures[$0.id] == nil }
            save(left + replaced.filter { old in !left.contains { $0.id == old.id } })
            problem = .failed(reason)
            // Makes macOS wait again for the one that was to be replaced.
            _ = await arrange()
        } else if let entry, new[entry] == nil {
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

    public func customizeRule(for event: ReminderSubject, replacing entry: Reminder.ID? = nil) {
        customizing = Customizing(event, replacing: entry, hasRule: true)
        showWindow(event)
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
    /// notifications. For a note that was deleted, or an event that was only in Tug.
    public func removeAll(of subjects: Set<ReminderSubject.ID>) async {
        let gone = Set(all.filter { subjects.contains($0.subject.id) }.map(\.id))
        guard !gone.isEmpty else { return }
        save(all.filter { !gone.contains($0.id) })
        await scheduler.cancel(gone)
        _ = await arrange()
    }

    // MARK: Reminders whose note changes

    /// The reminders of notes get the titles that these have now, and so does the notification that waits. Without a title, a reminder keeps its own.
    public func rename(_ noteTitle: (UUID) -> String?) async {
        func renamed(_ reminder: Reminder) -> Reminder {
            guard let title = reminder.subject.note.flatMap(noteTitle) else { return reminder }
            var reminder = reminder
            reminder.subject.title = title
            return reminder
        }
        // A note is saved after each pause in typing, and mostly keeps its title. What shows reminders isn't drawn again then.
        guard all.contains(where: { renamed($0) != $0 }) else { return }
        _ = await change { reminder, _ in renamed(reminder) }
        _ = await arrange()
    }

    // MARK: Reminders whose event changes

    public func apply(_ fates: [ReminderSubject.ID: EventFate]) async {
        let calendar = calendar(), time = now()
        missing = Dictionary(uniqueKeysWithValues: fates.filter { $0.value == .missing }.map { ($0.key, missing[$0.key] ?? time) })
        let hasChanged = await change { reminder, now in
            guard let fate = fates[reminder.subject.id] else { return reminder }
            return reminder.after(fate, at: now, in: calendar)
        }
        if hasChanged { _ = await arrange() }
    }

    public func save(_ event: ReminderSubject, adding rules: [ReminderRule], deleting gone: Set<Reminder.ID>, openedAt: Date) async {
        let calendar = calendar()
        let hasChanged = await change { reminder, _ in
            if gone.contains(reminder.id) { return nil }
            return reminder.subject.id == event.id ? reminder.saved(with: event, openedAt: openedAt, in: calendar) : reminder
        }
        if hasChanged { _ = await arrange() }
        await add(rules, to: event)
    }

    /// Nil: the reminder goes. False when nothing is different.
    private func change(_ new: (Reminder, Date) -> Reminder?) async -> Bool {
        check()
        let old = all, pairs = old.compactMap { reminder in new(reminder, checkedAt).map { (reminder, $0) } }
        // Each needs a second of its own, because macOS tells them apart by their ID. One that keeps its time comes first.
        var ids = Set(pairs.filter { $0.id == $1.id }.map(\.0.id))
        let changed = pairs.map { old, new in
            var new = new
            if new.id != old.id {
                while !ids.insert(new.id).inserted { new.dueAt += new.isDue(at: checkedAt) ? -1 : 1 }
            }
            return new
        }
        guard changed != old else { return false }

        outdated.formUnion(Set(changed).subtracting(old).map(\.id))
        save(changed)
        let gone = Set(old.map(\.id)).subtracting(changed.map(\.id))
        if !gone.isEmpty { await scheduler.cancel(gone) }
        return true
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
        saved.readable = Self.inOrder(reminders)
        storage.save(File(reminders: saved), to: Self.path)
    }

    private static func inOrder(_ reminders: [Reminder]) -> [Reminder] { reminders.sorted { ($0.dueAt, $0.id) < ($1.dueAt, $1.id) } }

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

        // In another time zone, 9:00 is another moment, and an event starts at another time of the day.
        let calendar = calendar()
        _ = await change { reminder, now in reminder.stoppedAt == nil ? reminder.after(.found(reminder.subject), at: now, in: calendar) : reminder }
        if zoneOfTexts != calendar.timeZone {
            zoneOfTexts = calendar.timeZone
            outdated.formUnion(waiting.filter { $0.subject.event != nil || $0.subject.note != nil }.map(\.id))
        }
        _ = await arrange()
    }

    /// Syncs now and then at every interval, until the task is cancelled. First, the reminders of notes get the titles that these have now: an older
    /// Tug didn't do that at each save, and people can change the files while Tug is closed.
    public func keepSynced(every interval: Duration = .seconds(300), noteTitle: @MainActor (UUID) -> String?) async {
        await rename(noteTitle)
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
            let wanted = waiting.prefix(Self.mostAtOnce), old = outdated
            outdated = []
            var failures: [Reminder.ID: String] = [:]

            // One that is just due can still wait for macOS to show it.
            let unwanted = pending.subtracting(wanted.map(\.id)).subtracting(history.map(\.id))
            if !unwanted.isEmpty { await scheduler.cancel(unwanted) }
            // One with the same ID takes the place of the one that waits.
            for reminder in wanted where !pending.contains(reminder.id) || old.contains(reminder.id) {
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
        planNextCheck()
        return failures
    }

    /// The history and its count change at the moment a reminder goes off, and `today` at midnight. Not at the next sync.
    private func planNextCheck() {
        nextCheck?.cancel()
        // By the last check, as `today`. Midnight can have passed since then, and by the time of now, this would wait for the next one.
        let midnight = calendar().dateInterval(of: .day, for: checkedAt)?.end
        guard let next = [waiting.first?.dueAt, midnight].compactMap(\.self).min() else { return }
        let delay = max(0, next.timeIntervalSince(now()))

        nextCheck = Task { [weak self] in
            // Without a tolerance, a long wait ends late: the longer, the later.
            try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(1))
            if !Task.isCancelled { await self?.sync() }
        }
    }
}
