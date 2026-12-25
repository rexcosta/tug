import Foundation
import Observation

/// The Android emulators and iOS simulators of this Mac. It reads them while someone can see the window, and what the person starts or
/// stops goes on when the window closes.
@MainActor @Observable
public final class EmulatorStore {
    /// What the right side shows.
    public enum Selection: Hashable, Sendable { case captures, device(Device.ID) }
    public enum State: Hashable, Sendable { case off, starting, running, stopping }
    /// Why a platform has no devices.
    public enum Gap: Hashable, Sendable { case notInstalled(Device.Platform), empty(Device.Platform) }
    /// What the person has to know about a device.
    public enum Message: Hashable, Sendable { case text(String) }

    private enum Key {
        static let lastDevice = "lastDevice"
    }

    private struct PlatformState {
        var isInstalled: Bool
        /// Of the last answer. They stay when the next one is an error.
        var devices: [Device]?
        var problem: String?
        var readAt: Date?
        /// Goes up at the end of each start and stop. What was asked for before doesn't count.
        var round = 0
    }

    private static let pause: Duration = .seconds(5)

    public var search = ""
    /// Whether someone can see the window. The window says so.
    public var isVisible = false {
        didSet { for poll in polls.values { poll.isOn = isVisible } }
    }

    private var platforms: [Device.Platform: PlatformState]
    /// Those that Tug starts or stops now. This wins over what the tools say.
    private var changing: [Device.ID: State] = [:]
    /// Those that aren't off, in the order in which they came up.
    private var order: [Device.ID] = []
    private var messages: [Device.ID: Message] = [:]
    private var chosen: Selection?
    /// How many wait for a reading.
    private var askers = 0

    /// When the window opens, Tug chooses what it shows, once each of these has answered. The person can be faster.
    @ObservationIgnored private var unansweredBeforeChoice: Set<Device.Platform>?
    /// How often the window opened. An answer to a question from before the last time says nothing about now.
    @ObservationIgnored private var openings = 0
    /// One for each platform: `adb` can be stuck for half a minute, and Xcode doesn't have to wait for that.
    @ObservationIgnored private var polls: [Device.Platform: Poll] = [:]

    @ObservationIgnored private let tools: [Device.Platform: any DeviceTools]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let showSimulator: @MainActor (String) -> Void
    @ObservationIgnored private let now: () -> Date

    /// With the tools on this Mac. `showSimulator` gets the UDID of a simulator, and opens its window.
    public convenience init(showSimulator: @escaping @MainActor (String) -> Void) {
        self.init(tools: .onThisMac, defaults: .standard, showSimulator: showSimulator, now: Date.init, wait: { try? await Task.sleep(for: $0) })
    }

    init(
        tools: [Device.Platform: any DeviceTools], defaults: UserDefaults, showSimulator: @escaping @MainActor (String) -> Void,
        now: @escaping () -> Date, wait: @escaping @MainActor (Duration) async -> Void
    ) {
        self.tools = tools
        self.defaults = defaults
        self.showSimulator = showSimulator
        self.now = now
        // Known at once, so the window can open on the right screen.
        platforms = tools.mapValues { PlatformState(isInstalled: $0.isInstalled) }
        unansweredBeforeChoice = Set(tools.keys)
        for platform in tools.keys {
            polls[platform] = Poll { await wait(Self.pause) } read: { [weak self] in await self?.read(platform) }
        }
    }

    // MARK: The list

    private var devices: [Device] { Device.Platform.allCases.flatMap { platforms[$0]?.devices ?? [] } }
    private var found: [Device] { devices.filter { $0.matches(search) } }

    /// Those that start, run or stop, in the order in which they came up.
    public var running: [Device] {
        let found = found
        return order.compactMap { id in found.first { $0.id == id } }
    }
    /// The others.
    public var groups: [DeviceGroup] { found.filter { state(of: $0.id) == .off }.grouped() }
    /// Whatever the person searches for.
    public var runningCount: Int { order.count }

    /// False while there is nothing to show yet.
    public var hasRead: Bool { needsSetup || platforms.values.contains { $0.devices != nil || $0.problem != nil } }
    /// Neither platform is there. One of them is enough.
    public var needsSetup: Bool { !platforms.values.contains(where: \.isInstalled) }
    public var gaps: [Gap] {
        Device.Platform.allCases.compactMap { platform in
            guard platforms[platform]?.isInstalled == true else { return .notInstalled(platform) }
            return platforms[platform]?.devices == [] ? .empty(platform) : nil
        }
    }

    /// Why a platform couldn't be read. Its devices of the time before stay.
    public var problem: String? {
        let problems = Device.Platform.allCases.compactMap { platforms[$0]?.problem }
        return problems.isEmpty ? nil : problems.joined(separator: " · ")
    }
    /// The last time that nothing was wrong.
    public var readAt: Date? {
        let installed = platforms.values.filter(\.isInstalled)
        let times = installed.compactMap(\.readAt)
        return times.count == installed.count ? times.min() : nil
    }

    // MARK: A device

    public func state(of id: Device.ID) -> State {
        if let state = changing[id] { return state }
        return switch device(id)?.power {
        case .starting: .starting
        case .on: .running
        case .stopping: .stopping
        case .off, nil: .off
        }
    }

    /// Until the person tries again, or has seen it and selects something else.
    public func message(of id: Device.ID) -> Message? { messages[id] }

    private func device(_ id: Device.ID) -> Device? { platforms[id.platform]?.devices?.first { $0.id == id } }

    /// Ends when the tools are done, which can take half a minute.
    public func start(_ id: Device.ID) async {
        guard state(of: id) == .off else { return }
        await change(id, .starting, to: .on) { tools async throws(DeviceError) in try await tools.start(id) }
    }

    public func stop(_ id: Device.ID) async {
        guard state(of: id) == .running else { return }
        await change(id, .stopping, to: .off) { tools async throws(DeviceError) in try await tools.stop(id) }
    }

    /// In a task of its own, so it doesn't end with the window.
    private func change(
        _ id: Device.ID, _ state: State, to power: Device.Power, _ call: @escaping @Sendable (any DeviceTools) async throws(DeviceError) -> Void
    ) async {
        guard let tools = tools[id.platform] else { return }
        changing[id] = state
        messages[id] = nil
        noteWhatRuns()
        await Task {
            let result = await attempt { () async throws(DeviceError) in try await call(tools) }
            changing[id] = nil
            platforms[id.platform]?.round += 1
            switch result {
            case .success:
                if let index = platforms[id.platform]?.devices?.firstIndex(where: { $0.id == id }) { platforms[id.platform]?.devices?[index].power = power }
                // An Android emulator opens its own window.
                if power == .on, id.platform == .iOS { showSimulator(id.name) }
            case .failure(let error):
                messages[id] = words(for: error, id.platform).map(Message.text)
            }
            noteWhatRuns()
            ask(id.platform)
        }.value
    }

    private func noteWhatRuns() {
        let on = devices.map(\.id).filter { state(of: $0) != .off }
        order = order.filter(on.contains) + on.filter { !order.contains($0) }
    }

    /// Nil for a call that was cancelled.
    private func words(for error: DeviceError, _ platform: Device.Platform) -> String? {
        switch error {
        case .failed(let words): words
        case .notInstalled: platform == .android ? "The Android Emulator isn’t on this Mac." : "Xcode isn’t on this Mac."
        case .cancelled: nil
        }
    }

    // MARK: The selection

    /// Set by the person. Tug itself chooses only when the window opens.
    public var selection: Selection? {
        get { chosen }
        set {
            unansweredBeforeChoice = nil
            guard newValue != chosen else { return }
            // They have seen what was wrong there.
            if case .device(let id) = chosen { messages[id] = nil }
            select(newValue)
        }
    }

    public var selectedDevice: Device? {
        guard case .device(let id) = chosen else { return nil }
        return device(id)
    }

    private func select(_ selection: Selection?) {
        chosen = selection
        if case .device(let id) = selection { defaults.set("\(id)", forKey: Key.lastDevice) }
    }

    /// The device of the last time, or one that runs if that one is off.
    private func choose() {
        guard chosen != .captures else { return }
        let last = defaults.string(forKey: Key.lastDevice).flatMap(Device.ID.init).flatMap(device)
        if let last, order.isEmpty || order.contains(last.id) { select(.device(last.id)) } else if let first = order.first { select(.device(first)) }
    }

    // MARK: Reading

    /// Whether the person waits for an answer. The readings every 5 seconds don't count.
    public var isReading: Bool { askers > 0 }

    /// The window opens.
    public func opened() {
        openings += 1
        unansweredBeforeChoice = Set(tools.keys)
        isVisible = true
    }

    public func closed() { isVisible = false }

    /// The window comes to the front. The person may have installed something, or started a device somewhere else.
    public func cameToFront() {
        for platform in tools.keys { ask(platform) }
    }

    /// For the person, who wants to see now what is there.
    public func refresh() {
        askers += 1
        Task {
            await readEverything()
            askers -= 1
        }
    }

    /// Returns after a reading that began after the call.
    public func read() async {
        askers += 1
        await readEverything()
        askers -= 1
    }

    private func readEverything() async {
        for reading in tools.keys.map(ask) { await reading.value }
    }

    @discardableResult private func ask(_ platform: Device.Platform) -> Task<Void, Never> {
        Task { await polls[platform]?.now() }
    }

    private func read(_ platform: Device.Platform) async {
        guard let tools = tools[platform], let round = platforms[platform]?.round else { return }
        let (readAt, opening) = (now(), openings)
        var result: Result<[Device], DeviceError> = .failure(.notInstalled)
        if tools.isInstalled { result = await attempt { () async throws(DeviceError) in try await tools.devices() } }
        // The start or the stop that ended meanwhile asks again.
        guard platforms[platform]?.round == round else { return }

        switch result {
        case .success(let devices): platforms[platform] = PlatformState(isInstalled: true, devices: devices, readAt: readAt, round: round)
        case .failure(.notInstalled): platforms[platform] = PlatformState(isInstalled: false, round: round)
        case .failure(let error):
            platforms[platform]?.isInstalled = true
            platforms[platform]?.problem = words(for: error, platform)
        }
        noteWhatRuns()

        guard opening == openings else { return }
        unansweredBeforeChoice?.remove(platform)
        if unansweredBeforeChoice?.isEmpty == true {
            unansweredBeforeChoice = nil
            choose()
        }
    }
}
