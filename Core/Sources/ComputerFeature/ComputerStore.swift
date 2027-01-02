import Foundation
import Observation
import Shared

/// What uses this Mac. It reads while someone can see the window, and when the card on the dashboard asks. It saves nothing of that.
@MainActor @Observable
public final class ComputerStore {
    /// What the right side shows.
    enum Selection: Hashable, Sendable { case mac, row(Row.Kind) }
    enum Order: String, CaseIterable, Sendable { case memory, processor }

    /// What the card on the dashboard shows.
    struct Glance: Equatable, Sendable {
        let numbers: MacNumbers
        /// The heaviest in memory first. Without System and Other programs, which nobody can quit.
        let rows: [Row]
        let at: Date

        init(numbers: MacNumbers, rows: [Row], at: Date) {
            self.numbers = numbers
            self.rows = rows.filter { $0.id != .system && $0.id != .others }
            self.at = at
        }
    }

    static let pause: Duration = .seconds(2)
    /// Before the second reading, so that the processor numbers come fast.
    static let firstPause: Duration = .milliseconds(500)
    static let diskPause: Duration = .seconds(60)
    /// `ps` costs more than a reading, so it runs less often.
    static let systemPause: Duration = .seconds(6)
    /// How long a row stays after it got small. Without this, rows would come and go with each reading.
    static let rowStays: TimeInterval = 60
    /// A reading that comes sooner after the one before is left out: the Mac counts its processor time in hundredths of a second, so a
    /// share over less says nothing. One click can ask for two readings, when it makes the window both seen and the front one.
    static let shortest = 0.4
    /// For the card, which asks every 10 seconds. A reading from longer ago is too old for a share: nobody could see the dashboard meanwhile.
    static let longest: TimeInterval = 15
    /// The same for `ps`, whose times have hundredths of a second for each program.
    static let shortestSystem: TimeInterval = 1
    /// An answer of `ps` from longer ago is too old for a share, as after the Mac slept.
    static let longestSystem: TimeInterval = 30
    /// `docker` costs more than `ps`, and takes a second or two to answer.
    static let dockerPause: Duration = .seconds(10)
    /// An answer of Docker that is younger than this is new enough. One click can ask twice, when it makes the window both seen and the
    /// front one.
    static let shortestDocker: TimeInterval = 1
    static let noSystem = "Tug can’t look inside macOS’s own programs on this Mac."
    static let noDocker = "Docker isn’t on this Mac."
    static let noDockerCommand = "Tug can’t find the docker command on this Mac."
    static let dockerElsewhere = "Docker works with another machine."
    static let dockerStopped = "Docker isn’t running."
    static let noContainers = "No container runs."
    static let noNumbers = "macOS gave no numbers for this Mac."
    private static let orderKey = "computerOrder"

    /// When the window opens: the row that the person clicked on the dashboard, and else the Mac.
    var selection = Selection.mac {
        didSet {
            guard selection != oldValue else { return }
            if oldValue == .row(.system) { forgetSystem() }
            turnReading()
        }
    }
    /// It belongs to this Mac, so it is in the preferences.
    var order: Order {
        didSet {
            defaults.set(order.rawValue, forKey: Self.orderKey)
            rows = inOrder(rows)
        }
    }
    /// Whether someone can see the window. The window says so.
    var isVisible = false {
        didSet {
            guard isVisible != oldValue else { return }
            // The reading before is old now, and so is the answer of `ps`. A share over the time that the window was hidden, or the Mac
            // slept, would mean nothing.
            if isVisible { (last, isFirstPause, psBefore) = (nil, true, nil) }
            turnReading()
        }
    }

    /// Nil until the first reading.
    private(set) var numbers: MacNumbers?
    /// In the chosen order.
    private(set) var rows: [Row] = []
    private(set) var disk: Disk?
    private(set) var mac: Mac?
    /// All that is inside System. Nil until `ps` has answered.
    private(set) var systemParts: [Part]?
    /// Why the inside of System is missing.
    private(set) var systemProblem: String?
    /// Why the Mac couldn't be read. What an earlier reading found stays.
    private(set) var problem: String?
    /// The last reading that was good.
    private(set) var readAt: Date?
    /// What Docker said last. Nil until it has answered.
    private(set) var docker: DockerAnswer?

    /// What the card on the dashboard shows. Nil until the first look. It stays when the window closes.
    private(set) var glance: Glance?

    /// Of the last reading, for the window or for the card.
    private var simulators: [String: SimulatorFacts] = [:]
    private var emulators: [String: EmulatorName] = [:]
    /// How many wait for a reading.
    private var askers = 0

    /// The reading before, for the processor shares.
    @ObservationIgnored private var last: Reading?
    /// The same for the card. Each reading of the window is one for the card too.
    @ObservationIgnored private var glanced: Reading?
    /// Of the last reading, for the names inside System. Unlike `last`, it stays when the window is seen again.
    @ObservationIgnored private var programs: [Program] = []
    @ObservationIgnored private var isFirstPause = true
    /// When each group was last large enough for a row.
    @ObservationIgnored private var largeAt: [Row.Kind: Date] = [:]
    /// The answer of `ps` before, for the shares inside System.
    @ObservationIgnored private var psBefore: (at: Date, lines: [Int32: PSLine])?
    /// When Docker answered last.
    @ObservationIgnored private var dockerAt: Date?
    @ObservationIgnored private var hasAskedForMac = false
    /// Each emulator is asked for its name once, until Tug quits.
    @ObservationIgnored private var askedEmulators: Set<String> = []

    /// Each has a poll of its own: a slow disk, a slow `ps` or a slow Docker must not hold the numbers of the Mac.
    @ObservationIgnored private lazy var macPoll = Poll { [weak self] in await self?.pauseAfterReading() } read: { [weak self] in await self?.readMac() }
    @ObservationIgnored private lazy var diskPoll = Poll { [wait] in await wait(Self.diskPause) } read: { [weak self] in await self?.readDisk() }
    @ObservationIgnored private lazy var systemPoll = Poll { [wait] in await wait(Self.systemPause) } read: { [weak self] in await self?.readSystem() }
    @ObservationIgnored private lazy var dockerPoll = Poll { [wait] in await wait(Self.dockerPause) } read: { [weak self] in await self?.readDocker() }

    @ObservationIgnored private let tools: any ComputerTools
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let limits = RowLimits()
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let wait: @MainActor (Duration) async -> Void

    /// With this Mac.
    public convenience init() {
        self.init(tools: LiveComputer(), defaults: .standard, now: Date.init, wait: { try? await Task.sleep(for: $0) })
    }

    init(tools: any ComputerTools, defaults: UserDefaults, now: @escaping () -> Date, wait: @escaping @MainActor (Duration) async -> Void) {
        self.tools = tools
        self.defaults = defaults
        self.now = now
        self.wait = wait
        order = defaults.string(forKey: Self.orderKey).flatMap(Order.init) ?? .memory
    }

    // MARK: What shows

    var selectedRow: Row? {
        guard case .row(let kind) = selection else { return nil }
        return rows.first { $0.id == kind }
    }

    /// The simulators and emulators that run, in the order of the list.
    var devices: [Row] {
        rows.filter { if case .simulator = $0.id { true } else if case .emulator = $0.id { true } else { false } }
    }

    /// "Safari", "claude", "iPhone 18 Pro", "Medium Phone", "System", "Other programs".
    func title(of kind: Row.Kind) -> String {
        switch kind {
        case .app(let folder):
            let name = folder.split(separator: "/").last.map(String.init) ?? folder
            return name.hasSuffix(".app") ? String(name.dropLast(".app".count)) : name
        case .program(let name): return name
        case .simulator(let udid): return simulators[udid]?.name ?? "Simulator"
        // Until the tools of Android have answered, and when they can't: the name of the AVD itself.
        case .emulator(let avd): return emulators[avd]?.name ?? avd
        case .docker: return "Docker"
        case .system: return "System"
        case .others: return "Other programs"
        }
    }

    /// The small line of a row: "14 processes", "iOS simulator · iOS 27.0", "Android emulator · API 36", "macOS itself", or "".
    func detail(of row: Row) -> String {
        switch row.id {
        case .app, .program: row.count > 1 ? "\(row.count.formatted()) processes" : ""
        // When Docker gave no list, the line counts its processes, as for an app.
        case .docker: containerCount ?? (row.count > 1 ? "\(row.count.formatted()) processes" : "")
        case .simulator(let udid):
            switch simulators[udid]?.system {
            case let system? where system.hasPrefix("iOS"): "iOS simulator · \(system)"
            case let system?: "Simulator · \(system)"
            case nil: "Simulator"
            }
        case .emulator(let avd): emulators[avd]?.apiLevel.map { "Android emulator · API \($0)" } ?? "Android emulator"
        case .system: "macOS itself"
        case .others: "\(row.count.formatted()) processes"
        }
    }

    /// What the window lists inside a row: in the order of the list, and with one line for the rest after the 30 first.
    func inside(_ row: Row) -> [Part] {
        (row.id == .system ? systemParts ?? [] : row.parts).listed(byProcessor: order == .processor, limit: limits.parts)
    }

    private func inOrder(_ rows: [Row]) -> [Row] {
        rows.sorted { first, second in
            // Those without a share come last.
            let (one, other) = order == .processor ? (first.processor ?? -1, second.processor ?? -1) : (0, 0)
            if one != other { return one > other }
            return first.memory != second.memory ? first.memory > second.memory : first.id.text < second.id.text
        }
    }

    // MARK: Docker

    /// The row of Docker Desktop, while its programs run.
    private var dockerRow: Row? { rows.first { $0.id == .docker } }

    /// The containers that run, in the order of the list.
    var containers: [Container] {
        guard case .running(let found) = docker else { return [] }
        return found.sorted { first, second in
            // Those without a share come last.
            let (one, other) = order == .processor ? (first.processor ?? -1, second.processor ?? -1) : (0, 0)
            if one != other { return one > other }
            if (first.memory ?? 0) != (second.memory ?? 0) { return (first.memory ?? 0) > (second.memory ?? 0) }
            return first.name != second.name ? first.name < second.name : first.id < second.id
        }
    }

    /// The share of the whole Mac that a container uses. Docker counts one core as 100, so Tug divides its number by the cores of the
    /// Mac. Nil when Docker didn't say, and until the Mac's cores are known.
    func share(of container: Container) -> Double? {
        guard let cores = numbers?.cores, cores > 0 else { return nil }
        return container.processor.map { $0 / Double(cores) }
    }

    /// What all containers hold together. Nil when none says.
    var containerMemory: UInt64? {
        guard case .running(let found) = docker else { return nil }
        let known = found.compactMap(\.memory)
        // The sizes are what a command wrote. Together they can be more than a count of bytes holds, and that must not end Tug.
        return known.isEmpty ? nil : known.reduce(0) { sum, memory in
            let (more, isTooMuch) = sum.addingReportingOverflow(memory)
            return isTooMuch ? .max : more
        }
    }

    /// "3 containers", "1 container", "No containers". Nil when Docker gave no list.
    private var containerCount: String? {
        guard case .running(let found) = docker else { return nil }
        return found.isEmpty ? "No containers" : found.count == 1 ? "1 container" : "\(found.count.formatted()) containers"
    }

    /// What the window says in place of the containers. Nil while there are some to list, and before Docker has answered.
    var dockerNote: String? {
        switch docker {
        case nil: nil
        // While Docker Desktop runs, Docker is on this Mac: only its command is in none of the places where Tug looks.
        case .missing: dockerRow == nil ? Self.noDocker : Self.noDockerCommand
        case .elsewhere: Self.dockerElsewhere
        case .stopped: Self.dockerStopped
        case .running(let found): found.isEmpty ? Self.noContainers : nil
        }
    }

    /// What Docker said when it gave no answer, for the help of the note.
    var dockerHelp: String? {
        if case .stopped(let words) = docker, !words.isEmpty { words } else { nil }
    }

    /// What stands next to the title of the box: "3 containers · holds 4.8 GB". "" when there is nothing to say.
    var dockerSummary: String {
        let count: String? = if case .running(let found) = docker, !found.isEmpty { containerCount } else { nil }
        return [count, dockerRow.map { "holds \(memoryText($0.memory))" }].compactMap(\.self).joined(separator: " · ")
    }

    /// The sentence under the containers, inside the row Docker. The containers are inside Docker's virtual machine, so their memory is a
    /// part of what Docker holds.
    func dockerSentence(_ row: Row) -> String {
        "Docker itself holds \(memoryText(row.memory)) on this Mac." + (containerMemory.map { " Its containers use \(memoryText($0)) of that." } ?? "")
    }

    // MARK: The window

    func opened() {
        isVisible = true
        guard !hasAskedForMac else { return }
        // It doesn't change, so once is enough.
        hasAskedForMac = true
        Task { mac = await tools.mac() }
    }

    /// Forgets what it read: Tug keeps nothing of it. The card on the dashboard has the last numbers until its next look.
    func closed() {
        isVisible = false
        selection = .mac
        (numbers, rows, disk, problem, readAt, last, largeAt, programs) = (nil, [], nil, nil, nil, nil, [:], [])
        (docker, dockerAt) = (nil, nil)
        forgetSystem()
    }

    /// The person may have started or quit something meanwhile.
    func cameToFront() {
        Task { await macPoll.now() }
        // In a task of its own: Docker takes seconds, and the numbers of the Mac don't wait for it.
        Task { await dockerPoll.now() }
    }

    // MARK: The dashboard

    /// Reads the Mac for the card, also while the window is closed. While someone can see the window, both show the same.
    func look() async {
        if isVisible { return await macPoll.now() }
        let reading = await tools.reading()
        guard reading.machine != nil else { return problem = Self.noNumbers }
        if let glanced, reading.at - glanced.at <= Self.longest { return show(reading) }
        // A share of the processor needs a reading from a moment before.
        glanced = reading
        await wait(Self.firstPause)
        show(await tools.reading())
    }

    private func show(_ reading: Reading) {
        // The window may have read meanwhile.
        if let glanced, reading.at - glanced.at < Self.shortest { return }
        guard let numbers = MacNumbers(reading, before: glanced) else { return problem = Self.noNumbers }
        let found = reading.rows(before: glanced, limits: limits)
        glance = Glance(numbers: numbers, rows: found, at: now())
        (glanced, simulators, problem) = (reading, reading.simulators, nil)
        askForNames(of: found)
    }

    // MARK: Reading

    private func turnReading() {
        macPoll.isOn = isVisible
        diskPoll.isOn = isVisible
        systemPoll.isOn = isVisible && selection == .row(.system)
        // Whatever is selected: the list says how many containers run.
        dockerPoll.isOn = isVisible
    }

    /// Whether the person waits for an answer. The readings every 2 seconds don't count.
    var isReading: Bool { askers > 0 }

    /// For the person, who wants to see now what is there.
    public func refresh() {
        // At once, so that the button turns into a spinner with the click.
        askers += 1
        Task {
            await readEverything()
            askers -= 1
        }
    }

    private func readEverything() async {
        // At the same time as the others, and waited for last: Docker takes seconds to answer.
        async let asked: Void = dockerPoll.now()
        await macPoll.now()
        await diskPoll.now()
        if selection == .row(.system) { await systemPoll.now() }
        await asked
    }

    private func pauseAfterReading() async {
        let length = isFirstPause ? Self.firstPause : Self.pause
        isFirstPause = false
        await wait(length)
    }

    private func readMac() async {
        let reading = await tools.reading()
        // An answer that comes after the window was closed would bring back what was forgotten.
        guard isVisible else { return }
        if let last, reading.at - last.at < Self.shortest { return }
        guard let numbers = MacNumbers(reading, before: last) else { return problem = Self.noNumbers }
        let moment = now()
        let kept = largeAt.filter { moment.timeIntervalSince($0.value) < Self.rowStays }
        var keeping = Set(kept.keys)
        // The selected row stays while its program runs, however small it gets. It goes only when the program quits.
        if case .row(let kind) = selection { keeping.insert(kind) }
        let found = reading.rows(before: last, limits: limits, keeping: keeping)
        largeAt = kept
        for row in found where limits.isLarge(row) { largeAt[row.id] = moment }

        self.numbers = numbers
        rows = inOrder(found)
        simulators = reading.simulators
        (last, programs, readAt, problem) = (reading, reading.programs, moment, nil)
        glanced = reading
        // The first reading of the window has no share yet. The card keeps what it has for that half second.
        if numbers.processor != nil { glance = Glance(numbers: numbers, rows: found, at: moment) }
        // The program of the selected row quit.
        if case .row = selection, selectedRow == nil { selection = .mac }
        askForNames(of: found)
    }

    private func askForNames(of rows: [Row]) {
        for case .emulator(let avd) in rows.map(\.id) where askedEmulators.insert(avd).inserted {
            // In a task of its own: the tools of Android can take more than a second.
            Task { if let name = await tools.emulator(avd: avd) { emulators[avd] = name } }
        }
    }

    private func readDisk() async {
        // When macOS says nothing this time, the number from before stays.
        if let disk = await tools.disk(), isVisible { self.disk = disk }
    }

    private func readSystem() async {
        let answer = await attempt { [tools] () async throws(ComputerError) in try await tools.psLines() }
        guard isVisible, selection == .row(.system) else { return }
        switch answer {
        case .success(let lines):
            let moment = now()
            let passed = psBefore.map { moment.timeIntervalSince($0.at) }
            // What shows stays, with the answer from before.
            if let passed, passed < Self.shortestSystem { return }
            let before = passed.map { $0 < Self.longestSystem } == true ? psBefore : nil
            systemParts = ComputerFeature.systemParts(
                now: lines, before: before?.lines, seconds: before == nil ? 0 : passed ?? 0, programs: programs, cores: numbers?.cores ?? 0
            )
            (psBefore, systemProblem) = ((moment, lines), nil)
        case .failure:
            (systemParts, systemProblem, psBefore) = (nil, Self.noSystem, nil)
        }
    }

    private func readDocker() async {
        if let dockerAt, now().timeIntervalSince(dockerAt) < Self.shortestDocker { return }
        let answer = await tools.docker()
        // An answer that comes after the window was closed would bring back what was forgotten.
        guard isVisible else { return }
        (docker, dockerAt) = (answer, now())
    }

    private func forgetSystem() {
        (systemParts, systemProblem, psBefore) = (nil, nil, nil)
    }
}
