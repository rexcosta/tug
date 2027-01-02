import AppKit
import Observation
import Shared

/// What the Calendar window shows: the events of the Calendar app, which it reads only while the window is open and keeps in memory only, and
/// those that are only in Tug. For the dashboard, it has those that come next. It also keeps the reminders of events with their events, and that
/// from the start of Tug on.
@MainActor @Observable
public final class CalendarStore {
    enum Selection: Hashable, Sendable {
        /// A row. An event over several days has one on each.
        case event(CalendarEvent.ID, on: Day)
        /// A row too. It is on one day only.
        case reminder(Reminder.ID)
        /// The event of a reminder, until Tug finds it. It stays when there is no such event any more.
        case subject(ReminderSubject)
    }

    /// What the right side shows. For a reminder of an event, that is the event.
    enum Page { case event(CalendarEvent), reminder(Reminder) }

    /// What decides when the window reads the Calendar app.
    struct Trigger: Hashable, Sendable {
        fileprivate let days: ClosedRange<Day>
        fileprivate let round: Int
    }

    /// What was read of the Calendar app.
    private struct Found {
        let days: ClosedRange<Day>
        let reading: MacReading
        /// The same ones, as the window shows them.
        let events: [CalendarEvent]
    }

    /// What `events.json` holds.
    private struct EventFile: Codable { var events: SavedList<OwnEvent> }

    static let eventPath = "events.json"
    private static let choicePath = "calendar.json"
    /// How many days the list covers.
    static let length = 60
    /// An account that syncs changes many events in a row.
    private static let timeToCollect: Duration = .milliseconds(500)

    private(set) var today: Day
    /// The first day of the list. The small month shows the month that it is in.
    private(set) var chosenDay: Day
    var selection: Selection? { didSet { seen = selected } }
    /// The selected event, as it was when Tug last read its days. By now, the list can be months away from them.
    private var seen: CalendarEvent?
    /// What the sheet shows, while it is open.
    var editing: EventDraft?
    /// The one that the person is asked about before it goes.
    var deleting: OwnEvent?
    /// That of the Mac, but always Gregorian.
    private(set) var calendar: Calendar

    private(set) var access: CalendarAccess
    /// Nil until something was read, and without access.
    private var found: Found?
    /// Goes up when the Calendar app should be read again.
    private var round = 0
    /// The same as `found`, but for the dashboard: the window can be months away from what comes next.
    private var ahead: Found?
    /// When Tug last looked for what comes next. Nil as long as nobody has asked for it.
    private var lookedAheadAt: Date?
    /// How many of these looks there were.
    @ObservationIgnored private var looksAhead = 0
    /// Which of them `ahead` is from.
    @ObservationIgnored private var answeredLook = 0
    /// In the order in which the person made them.
    private var ownEvents: [OwnEvent] {
        get { savedEvents.readable }
        set { savedEvents.readable = newValue }
    }
    /// How many of the saved ones this Tug can't read. They don't show, and stay in the file for a newer Tug.
    var unreadableCount: Int { savedEvents.unreadableCount }
    private var savedEvents: SavedList<OwnEvent>
    private var choices: CalendarChoices {
        didSet { if choices != oldValue { storage.save(choices, to: Self.choicePath) } }
    }

    private let follower: EventFollower
    @ObservationIgnored private let mac: any MacCalendar
    @ObservationIgnored private let storage: any Storage
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendarOfTheMac: () -> Calendar

    /// With the Calendar app of this Mac.
    public convenience init(storage: any Storage) {
        self.init(mac: EventKitCalendar(), storage: storage, now: Date.init, calendar: { .current })
    }

    init(mac: any MacCalendar, storage: any Storage, now: @escaping () -> Date, calendar calendarOfTheMac: @escaping () -> Calendar) {
        self.mac = mac
        follower = EventFollower(mac: mac, now: now, calendar: calendarOfTheMac)
        self.storage = storage
        self.now = now
        self.calendarOfTheMac = calendarOfTheMac
        let calendar = Calendar.gregorian(like: calendarOfTheMac())
        self.calendar = calendar
        today = Day(now(), in: calendar)
        chosenDay = Day(now(), in: calendar)
        access = mac.access
        savedEvents = storage.load(EventFile.self, from: Self.eventPath)?.events ?? SavedList()
        choices = storage.load(CalendarChoices.self, from: Self.choicePath) ?? CalendarChoices()
    }

    // MARK: What shows

    var month: MonthGrid { MonthGrid(around: chosenDay, in: calendar) }

    /// The chosen day, and those after it that have something. `reminders`: all of Tug.
    func days(with reminders: [Reminder]) -> [DayRows] {
        dayRows(of: shownEvents(in: found), shown(reminders), from: chosenDay, count: Self.length, in: calendar)
    }

    /// The last one that the list covers.
    var lastDay: Day { chosenDay.adding(Self.length - 1) }

    /// For the days of the small month that have something.
    func marks(with reminders: [Reminder]) -> [Day: DayMarks] {
        let month = month, events = shownEvents(in: found)
        let days = dayRows(of: events, shown(reminders), from: month.days.lowerBound, count: month.weeks.count * 7, in: calendar)
        return Dictionary(uniqueKeysWithValues: days.filter { !$0.items.isEmpty }.map { day in
            let here = Set(day.rows.map(\.event.calendar?.id)), calendars = calendars.filter { here.contains($0.id) }
            return (day.day, DayMarks(calendars: calendars, hasOwn: here.contains(nil), count: day.rows.count, reminders: day.reminders.count))
        })
    }

    /// Whether Tug hasn't read yet what shows. A day without events isn't free then: nobody knows.
    var isWaiting: Bool {
        guard access == .full else { return false }
        guard let read = found?.days else { return true }
        let shown = month.days
        return shown.lowerBound < read.lowerBound || max(shown.upperBound, lastDay) > read.upperBound
    }

    /// Nil when no event is selected, or when it is gone.
    var selected: CalendarEvent? { if case .event(let id, _) = selection { event(id) } else { nil } }

    /// Nil when it is gone. A hidden one is still there.
    private func event(_ id: CalendarEvent.ID) -> CalendarEvent? {
        if let event = (macEvents + ownEvents.map(CalendarEvent.init)).first(where: { $0.id == id }) { return event }
        // Nobody knows whether it is gone when Tug didn't read its days this time.
        guard let seen, seen.id == id, found?.days.overlaps(seen.time.days(in: calendar)) != true else { return nil }
        return seen
    }

    /// What a selection is about. Nil when it is gone. `reminders`: all of Tug.
    func page(of selection: Selection, in reminders: [Reminder]) -> Page? {
        switch selection {
        case .event(let id, _): return event(id).map(Page.event)
        case .subject(let subject): return event(of: subject).map(Page.event)
        case .reminder(let id):
            guard let reminder = reminders.first(where: { $0.id == id }) else { return nil }
            return event(of: reminder.subject).map(Page.event) ?? .reminder(reminder)
        }
    }

    /// The event of a reminder that the person clicked, while Tug hasn't found it.
    var sought: ReminderSubject? { if case .subject(let subject) = selection { subject } else { nil } }

    /// What Tug says about an event that it can't find. Nil while it still looks.
    func searchResult(for event: CalendarEvent) -> String? {
        guard case .reminder(let subject) = event.source else { return nil }
        if event.calendar != nil, access == .full {
            // What the window has read is only around the chosen day.
            let isRead = found?.days.contains(event.time.days(in: calendar).lowerBound) == true
            let fate = follower.fates[subject.id] ?? (isRead ? found?.reading.look(for: subject, at: now(), in: calendar).fate : nil)
            guard let fate else { return nil }
            if fate == .missing { return Reminder.notInCalendar }
        }
        return "Tug can’t find this event."
    }

    private var macEvents: [CalendarEvent] { found?.events ?? [] }

    /// Without those that the person hid, and with those that are only in Tug.
    private func shownEvents(in found: Found?) -> [CalendarEvent] {
        let hidden = Set((found?.reading.calendars ?? []).filter(isHidden).map(\.id))
        let shown = (found?.events ?? []).filter { event in !hidden.contains { $0 == event.calendar?.id } }
        return shown + (hidesOwn ? [] : ownEvents.map(CalendarEvent.init))
    }

    /// Those that show. On its own days, an event has an alarm clock for its reminders.
    private func shown(_ reminders: [Reminder]) -> [Reminder] {
        guard showsReminders else { return [] }
        return reminders.filter { reminder in
            guard reminder.stoppedAt == nil else { return false }
            guard let event = reminder.subject.event else { return true }
            let isHidden = event.mac.map { isHidden(MacCalendarInfo($0.calendar)) } ?? hidesOwn
            return !isHidden && !event.time.days(in: calendar).contains(Day(reminder.dueAt, in: calendar))
        }
    }

    // MARK: Days

    func choose(_ day: Day) { chosenDay = day }
    func goToToday() { chosenDay = today }
    /// To the same day of another month, or to its last one when it is too short.
    func move(months: Int) { chosenDay = chosenDay.adding(months, .month) }

    /// When the Mac wakes up, macOS can say too late that a new day began.
    func lookAtTheDay() { if Day(now(), in: calendar) != today { timeChanged() } }

    /// Midnight has passed, or the Mac has another time zone. Who looks at today goes on to the new day.
    func timeChanged() {
        calendar = .gregorian(like: calendarOfTheMac())
        let isToday = chosenDay == today
        today = Day(now(), in: calendar)
        if isToday { chosenDay = today }
        readAgain()
    }

    /// The window closed. The next one starts with today, and with nothing selected.
    func leave() {
        goToToday()
        (selection, editing, deleting) = (nil, nil, nil)
    }

    // MARK: The Calendar app

    /// The window calls `read` when it opens, and again whenever this changes.
    var readTrigger: Trigger { Trigger(days: daysToRead(around: chosenDay), round: round) }

    /// Whole months, and more than shows. So going through the days and the months has no gaps.
    private func daysToRead(around day: Day) -> ClosedRange<Day> {
        let first = day.adding(1 - day.day)
        return first.adding(-2, .month)...first.adding(4, .month).adding(-1)
    }

    /// What shows stays until the answer is there.
    func read() async {
        guard let answer = await read(around: chosenDay) else { return }
        found = answer
        choices.follow(answer.reading.calendars)
        findSought()
        keepSelection(among: answer.reading.events)
        seen = selected
    }

    /// Nil without access, and when nobody waits for it any more.
    private func read(around day: Day) async -> Found? {
        let days = daysToRead(around: day), range = days.lowerBound.start(in: calendar)..<days.upperBound.adding(1).start(in: calendar)
        guard look() else { return nil }
        var answer = await mac.read(range)
        // The access went away meanwhile, and is back. Once more, and not until it works: that could go on without end.
        if answer == nil, look() { answer = await mac.read(range) }
        guard !Task.isCancelled, look(), var reading = answer else { return nil }

        var known: Set<CalendarEvent.ID> = []
        reading.calendars.sort { $0.comesBefore($1) }
        reading.events.removeAll { !known.insert($0.eventID).inserted }
        return Found(days: days, reading: reading, events: reading.events.map(CalendarEvent.init))
    }

    /// An event that moves has another start, and so another ID here. It stays selected.
    private func keepSelection(among events: [MacEvent]) {
        guard selected == nil, case .event(.mac(let id, _, let home), _) = selection else { return }
        guard let event = events.first(where: { $0.id == id && $0.calendar.id == home && !$0.repeats }) else { return }
        selection = .event(CalendarEvent(event).id, on: event.time.days(in: calendar).lowerBound)
    }

    /// Only this makes macOS ask the person.
    func requestAccess() async {
        await mac.requestAccess()
        readAgain()
    }

    /// The access can be another one, because System Settings was in front.
    func cameToFront() { readAgain() }

    /// Also asks the accounts for what is new.
    public func refresh() {
        readAgain()
        Task { await mac.sync() }
    }

    /// Something can be different. The window reads again while it is open, and Tug looks for the events of the reminders. Once the dashboard has
    /// asked for what comes next, that follows too.
    private func readAgain() {
        if look() { round += 1 }
        if lookedAheadAt != nil { Task { await readAhead() } }
        lookAgain()
    }

    /// Whether Tug may read, without asking the person. If not, nothing of the Calendar app shows any more.
    private func look() -> Bool {
        access = mac.access
        if access != .full { (found, ahead, seen) = (nil, nil, nil) }
        return access == .full
    }

    // MARK: The event of a reminder

    /// What a reminder of this event keeps of it.
    func subject(of event: CalendarEvent) -> ReminderSubject { subject(of: event, in: found) }

    private func subject(of event: CalendarEvent, in found: Found?) -> ReminderSubject {
        switch event.source {
        case .own(let id): ReminderSubject(event: .init(own: id, time: event.time), title: event.title)
        case .mac(let mac): ReminderSubject(mac, among: found?.reading.events ?? [], in: calendar)
        case .reminder(let subject): subject
        }
    }

    /// Its ID. Each row of the list asks for it, and it needs no look at the other events.
    func subjectID(of event: CalendarEvent) -> ReminderSubject.ID {
        switch event.source {
        case .own(let id): ReminderSubject.id(ofEvent: id)
        case .mac(let mac): ReminderSubject(mac, among: [], in: calendar).id
        case .reminder(let subject): subject.id
        }
    }

    /// Goes to its day, and selects it. The window can still be closed.
    public func show(_ subject: ReminderSubject) {
        guard let event = subject.event else { return }
        lookAtTheDay()
        chosenDay = event.time.days(in: calendar).lowerBound
        selection = .subject(subject)
        findSought()
    }

    /// The event can have moved since then, and Tug may not have read anything yet.
    private func findSought() {
        guard let sought, let known = sought.event, let event = find(sought) else { return }
        // Unless the person has gone on to another day.
        if chosenDay == known.time.days(in: calendar).lowerBound { chosenDay = event.time.days(in: calendar).lowerBound }
        select(event)
    }

    /// When the selected reminder goes, or comes at another time, its event stays on the right. Both are all of Tug.
    func remindersChanged(from old: [Reminder], to new: [Reminder]) {
        guard case .reminder(let id) = selection, !new.contains(where: { $0.id == id }) else { return }
        if let event = old.first(where: { $0.id == id }).flatMap({ find($0.subject) }) { select(event) }
    }

    /// Also one whose days Tug hasn't read.
    private func select(_ event: CalendarEvent) {
        selection = .event(event.id, on: event.time.days(in: calendar).lowerBound)
        seen = event
    }

    /// Without the event, what the reminder has of it. Nil for one about something else.
    private func event(of subject: ReminderSubject) -> CalendarEvent? { find(subject) ?? CalendarEvent(subject, in: calendar) }

    private func find(_ subject: ReminderSubject) -> CalendarEvent? {
        if let own = subject.event?.own { return ownEvents.first { $0.id == own }.map(CalendarEvent.init) }
        return (followed[subject.id] ?? found?.reading.look(for: subject, at: now(), in: calendar).event).map(CalendarEvent.init)
    }

    // MARK: What comes next

    /// Those of today and the days after it, as many as the list covers, and each only once. What was over at the last look is left out.
    var next: [CalendarEvent] {
        let time = lookedAheadAt ?? now(), days = dayRows(of: shownEvents(in: ahead), from: today, count: Self.length, in: calendar)
        var known: Set<CalendarEvent.ID> = []
        return days.flatMap(\.rows).filter { ($0.end ?? .distantFuture) > time && known.insert($0.event.id).inserted }.map(\.event)
    }

    /// Whether Tug has read them. Without access, it has nothing to read.
    var knowsNext: Bool { access != .full || ahead != nil }

    /// The dashboard calls this every minute, because nobody says when an event is over.
    func lookAhead() async {
        lookAtTheDay()
        await readAhead()
    }

    private func readAhead() async {
        lookedAheadAt = now()
        looksAhead += 1
        let look = looksAhead
        // An older look can have its answer later.
        guard let answer = await read(around: today), look > answeredLook else { return }
        (ahead, answeredLook) = (answer, look)
        choices.follow(answer.reading.calendars)
    }

    /// Goes to its day, or to today when it has begun before, and selects it there. The window can still be closed.
    func show(next event: CalendarEvent) {
        lookAtTheDay()
        // What the window has can be old. It reads again, and until then it shows this.
        if let ahead { (found, round) = (ahead, round + 1) }
        chosenDay = max(event.time.days(in: calendar).lowerBound, today)
        selection = .event(event.id, on: chosenDay)
    }

    /// What a reminder of one of them keeps of it.
    func subject(ofNext event: CalendarEvent) -> ReminderSubject { subject(of: event, in: ahead) }

    // MARK: From the start of Tug on

    /// The events of the Calendar app that have reminders, as they are now.
    var followed: [ReminderSubject.ID: MacEvent] { follower.events }

    /// After an event got a reminder.
    func lookAgain() { follower.lookAgain() }

    /// Follows the day, the time zone, the Calendar app and the events of these reminders, also while the window is closed. Until the task is
    /// cancelled.
    public func follow(_ reminders: any EventReminding) async {
        await follow(reminders, center: .default) { try? await Task.sleep(for: $0) }
    }

    func follow(_ reminders: any EventReminding, center: NotificationCenter, wait: @escaping @MainActor (Duration) async -> Void) async {
        func each(_ name: Notification.Name, _ change: @escaping @MainActor () -> Void) -> Task<Void, Never> {
            Task { for await _ in center.notifications(named: name).map({ _ in () }) { change() } }
        }
        let tasks = [
            each(.NSCalendarDayChanged, timeChanged), each(.NSSystemTimeZoneDidChange, timeChanged),
            each(NSLocale.currentLocaleDidChangeNotification, timeChanged), each(NSApplication.didBecomeActiveNotification, cameToFront),
            Task {
                // macOS says when something changes, but not what.
                for await _ in mac.changes() {
                    await wait(Self.timeToCollect)
                    if !Task.isCancelled { readAgain() }
                }
            },
            Task {
                // The reminders of an event that is gone wait for it for a while, and then go too.
                while !Task.isCancelled {
                    await wait(.seconds(3600))
                    lookAgain()
                }
            },
            Task { await follower.follow(reminders, then: findSought) },
        ]
        await withTaskCancellationHandler {
            for task in tasks { await task.value }
        } onCancel: {
            for task in tasks { task.cancel() }
        }
    }

    // MARK: What the person chose

    /// By account, and then by name.
    var calendars: [MacCalendarInfo] { found?.reading.calendars ?? [] }

    /// Whether the events that are only in Tug are hidden.
    var hidesOwn: Bool {
        get { choices.hidesOwn }
        set { choices.hidesOwn = newValue }
    }

    var showsReminders: Bool {
        get { choices.showsReminders }
        set { choices.showsReminders = newValue }
    }

    /// Whether an event that is there doesn't show.
    var hidesSomething: Bool { hidesOwn || calendars.contains(where: isHidden) }

    func isHidden(_ calendar: MacCalendarInfo) -> Bool { choices.hides(calendar) }
    func hide(_ isHidden: Bool, _ calendar: MacCalendarInfo) { choices.hide(isHidden, calendar, among: calendars) }

    // MARK: Events that are only in Tug

    /// On the chosen day. An open sheet keeps what is in it.
    func newEvent() {
        guard editing == nil else { return }
        lookAtTheDay()
        editing = EventDraft(on: chosenDay, now: now(), in: calendar)
    }
    func edit(_ event: OwnEvent) { editing = EventDraft(event, now: now(), in: calendar) }

    /// Those in the sheet, as they are once the event is saved.
    func reminders(of draft: EventDraft, in reminders: any EventReminding) -> [EventDraft.ReminderRow] { draft.reminders(reminders.all, now: now()) }

    /// Nil for one of the Calendar app.
    func own(_ event: CalendarEvent) -> OwnEvent? { ownEvents.first { .own($0.id) == event.id } }

    /// The reminders of the event move along with it.
    func save(_ draft: EventDraft, telling reminders: any EventReminding) async {
        let event = draft.event
        save(event)
        // What was over when the sheet opened, its list has said all the time. What has passed since then can't be set, and the reminders say so.
        let rules = draft.rules.filter { $0.date(for: event.time, in: calendar) > draft.openedAt }
        await reminders.save(ReminderSubject(event), adding: rules, deleting: draft.gone, openedAt: draft.openedAt)
    }

    /// With all of its reminders.
    func delete(_ event: OwnEvent, telling reminders: any EventReminding) async {
        delete(event.id)
        await reminders.removeAll(of: [ReminderSubject.id(ofEvent: event.id)])
    }

    /// Adds an event, or changes the one with its ID. The window goes to it, so it can't stay hidden.
    func save(_ event: OwnEvent) {
        if let index = ownEvents.firstIndex(where: { $0.id == event.id }) {
            ownEvents[index] = event
        } else {
            ownEvents.append(event)
        }
        saveEvents()
        hidesOwn = false
        chosenDay = event.time.days(in: calendar).lowerBound
        selection = .event(.own(event.id), on: chosenDay)
    }

    func delete(_ id: OwnEvent.ID) {
        ownEvents.removeAll { $0.id == id }
        saveEvents()
        if case .event(.own(id), _) = selection { selection = nil }
    }

    private func saveEvents() { storage.save(EventFile(events: savedEvents), to: Self.eventPath) }
}
