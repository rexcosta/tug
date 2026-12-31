import Foundation
import Observation
import Shared

/// The Android emulators and iOS simulators of this Mac, and what was captured of them. It reads them while someone can see the window, and
/// when the dashboard asks. What the person starts goes on when the window closes.
@MainActor @Observable
public final class EmulatorStore {
    /// What the right side shows.
    enum Selection: Hashable, Sendable { case captures, device(Device.ID) }
    enum State: Hashable, Sendable { case off, starting, running, stopping }
    /// Why a platform has no devices.
    enum Gap: Hashable, Sendable { case notInstalled(Device.Platform), empty(Device.Platform) }
    /// What the person has to know about a device, or about the captures.
    enum Message: Hashable, Sendable {
        case text(String)
        /// macOS keeps Tug out of Documents.
        case noAccess
        /// It is complete, but it couldn't be moved to the others. `saveAgain` tries again.
        case videoElsewhere(URL, reason: String)
        /// It couldn't be copied to this Mac. `saveAgain` tries again, until the emulator goes off.
        case videoOnEmulator(reason: String)
    }
    /// How far a video is, from the press until it is saved.
    enum Video: Hashable, Sendable { case starting, running(since: Date), saving }
    /// What a device showed at a moment. It isn't live, and it isn't a capture.
    struct Picture: Equatable, Sendable {
        let png: Data
        let takenAt: Date
    }
    /// What decides when a picture is taken.
    struct PictureTrigger: Hashable, Sendable {
        fileprivate let display: Display?
        fileprivate let isRunning: Bool
        /// Goes up when the person wants a new one.
        fileprivate let round: Int
    }

    private enum Key {
        static let lastDevice = "lastDevice"
        static let hasCaptureFolder = "hasCaptureFolder"
    }

    fileprivate struct Display: Hashable {
        let device: Device.ID
        let screen: Device.Screen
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

    /// What was recorded.
    private struct Footage: Sendable {
        let recording: any DeviceRecording
        /// In a temporary folder of its own, because it isn't complete yet.
        let file: URL
        let startedAt: Date
        var folder: URL { file.deletingLastPathComponent() }
    }

    /// A video that Tug couldn't save. As long as Tug holds the recording, a video on an emulator stays there.
    private struct Unsaved {
        let device: Device.ID
        let footage: Footage
        let message: Message

        var isOnEmulator: Bool { if case .videoOnEmulator = message { true } else { false } }
        /// With Show in Finder, the person can move it to a place of their own.
        var wasMoved: Bool { !isOnEmulator && !FileManager.default.fileExists(atPath: footage.file.path) }
    }

    private struct Recorder {
        var video = Video.starting
        /// Gives nothing when it didn't start. Then the device has a message.
        let start: Task<Footage?, Never>
        /// Whatever ends the video first makes this, and everything else waits for it. False when the video couldn't be saved.
        var end: Task<Bool, Never>?
        var limit: Task<Void, Never>?
    }

    private static let pause: Duration = .seconds(5)
    /// Rows that the person only passes take no picture.
    private static let selectionPause: Duration = .milliseconds(300)
    /// macOS, or the person, wants Tug to quit.
    private static let longestQuit: Duration = .seconds(30)
    /// Shows only when the simulator runs. While it is off, everyone sees why the recording ended.
    private static let startedAgain = Message.text("The simulator started again, so the recording ended. The video is saved up to that point.")

    var search = ""
    /// Whether someone can see the window. The window says so.
    var isVisible = false {
        didSet { turnReading() }
    }
    /// Nil while there is no folder, or while Tug hasn't looked: it doesn't before the first capture.
    private(set) var captures: [Capture]?
    /// Why the folder can't be read. It must not look empty then.
    private(set) var capturesProblem: Message?
    /// Until the person has seen it.
    var trashProblem: String?

    private var platforms: [Device.Platform: PlatformState]
    /// Those that Tug starts or stops now. This wins over what the tools say.
    private var changing: [Device.ID: State] = [:]
    /// Those that aren't off, in the order in which they came up.
    private var order: [Device.ID] = []
    private var messages: [Device.ID: Message] = [:]
    private var chosen: Selection?
    /// The device that was selected last, also before Tug started.
    private var lastDevice: Device.ID?
    /// How many wait for a reading.
    private var askers = 0
    /// Until the person chooses, it is the outer one.
    private var screens: [Device.ID: Device.Screen] = [:]
    private var pictures: [Display: Picture] = [:]
    private var pictureProblems: [Display: String] = [:]
    /// The picture that is on its way.
    private var taking: (number: Int, trigger: PictureTrigger)?
    private var pictureRound = 0
    /// Those of which a screenshot is being taken.
    private var screenshots: Set<Device.ID> = []
    /// Of the devices that record. One that goes away ends its video, so Tug keeps looking when the window is closed.
    private var recorders: [Device.ID: Recorder] = [:] {
        didSet { turnReading() }
    }
    /// Only their messages say where these videos are. So those stay until the video is saved, whatever else the person does.
    private var unsaved: [Unsaved] = []
    /// Tug was to quit, and stayed because of a video.
    private var hasHeldQuit = false

    /// When the window opens, Tug chooses what it shows, once each of these has answered. The person can be faster. Nil while it is closed.
    @ObservationIgnored private var unansweredBeforeChoice: Set<Device.Platform>?
    /// The person chose on the dashboard, maybe before the window opened. So Tug doesn't choose until the window has closed.
    @ObservationIgnored private var isChosenOnDashboard = false
    /// How often the window opened. An answer to a question from before the last time says nothing about now.
    @ObservationIgnored private var openings = 0
    /// One for each platform: `adb` can be stuck for half a minute, and Xcode doesn't have to wait for that.
    @ObservationIgnored private var polls: [Device.Platform: Poll] = [:]
    /// Nor for macOS, which holds a look into Documents until the person has answered its question.
    @ObservationIgnored private lazy var folderPoll = Poll { [wait] in await wait(Self.pause) } read: { [weak self] in await self?.readFolder() }
    /// Tug started them, and they may still show the Apple logo.
    @ObservationIgnored private var justStarted: Set<Device.ID> = []
    /// How often each device went off. A picture that was asked for before says nothing about now.
    @ObservationIgnored private var ends: [Device.ID: Int] = [:]
    @ObservationIgnored private var pictureCount = 0

    @ObservationIgnored private let tools: [Device.Platform: any DeviceTools]
    @ObservationIgnored private let captureFolder: CaptureFolder
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let timeZone: TimeZone
    @ObservationIgnored private let showSimulator: @MainActor (String) -> Void
    @ObservationIgnored private let plays: @Sendable (URL) async -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let wait: @MainActor (Duration) async -> Void

    /// With the tools on this Mac.
    public convenience init() {
        self.init(
            tools: .onThisMac, folder: CaptureFolder(url: CaptureFolder.usual), defaults: .standard, timeZone: .autoupdatingCurrent,
            showSimulator: openSimulator, plays: Capture.plays, now: Date.init, wait: { try? await Task.sleep(for: $0) }
        )
    }

    /// `showSimulator` gets the UDID of a simulator, and opens its window.
    init(
        tools: [Device.Platform: any DeviceTools], folder: CaptureFolder, defaults: UserDefaults, timeZone: TimeZone,
        showSimulator: @escaping @MainActor (String) -> Void, plays: @escaping @Sendable (URL) async -> Bool, now: @escaping () -> Date,
        wait: @escaping @MainActor (Duration) async -> Void
    ) {
        self.tools = tools
        captureFolder = folder
        self.defaults = defaults
        self.timeZone = timeZone
        self.showSimulator = showSimulator
        self.plays = plays
        self.now = now
        self.wait = wait
        // Known at once, so the window can open on the right screen.
        platforms = tools.mapValues { PlatformState(isInstalled: $0.isInstalled) }
        lastDevice = defaults.string(forKey: Key.lastDevice).flatMap(Device.ID.init)
        for platform in tools.keys {
            polls[platform] = Poll { await wait(Self.pause) } read: { [weak self] in await self?.read(platform) }
        }
    }

    // MARK: The list

    private var devices: [Device] { Device.Platform.allCases.flatMap { platforms[$0]?.devices ?? [] } }
    private var on: [Device] { order.compactMap(device) }

    /// Those that start, run or stop, in the order in which they came up.
    var running: [Device] { on.filter { $0.matches(search) } }
    /// The others.
    var groups: [DeviceGroup] { devices.filter { state(of: $0.id) == .off && $0.matches(search) }.grouped() }
    /// Without those that start or stop, and whatever the person searches for.
    var runningCount: Int { order.count { state(of: $0) == .running } }

    /// For the dashboard, whatever the person searches for in the window: those that are on, and then the others, the most likely one first.
    /// One that Tug starts keeps its place until it runs. Otherwise it would move away under the pointer, and the next click would hit another one.
    var byUse: [Device] {
        let others = devices.filter { state(of: $0.id) == .off || changing[$0.id] == .starting }
        return on.filter { changing[$0.id] != .starting } + others.grouped().flatMap(\.devices).sorted { lastUse(of: $0) > lastUse(of: $1) }
    }
    /// The one that was selected last comes before all others. The tools of Android don't say when an emulator started.
    private func lastUse(of device: Device) -> Date { device.id == lastDevice ? .distantFuture : device.startedAt ?? .distantPast }

    /// False while there is nothing to show yet.
    var hasRead: Bool { needsSetup || platforms.values.contains { $0.devices != nil || $0.problem != nil } }
    /// Neither platform is there. One of them is enough.
    var needsSetup: Bool { !platforms.values.contains(where: \.isInstalled) }
    var gaps: [Gap] {
        Device.Platform.allCases.compactMap { platform in
            guard platforms[platform]?.isInstalled == true else { return .notInstalled(platform) }
            return platforms[platform]?.devices == [] ? .empty(platform) : nil
        }
    }

    /// Why a platform couldn't be read. Its devices of the time before stay.
    var problem: String? {
        let problems = Device.Platform.allCases.compactMap { platforms[$0]?.problem }
        return problems.isEmpty ? nil : problems.joined(separator: " · ")
    }
    /// The last time that nothing was wrong.
    var readAt: Date? {
        let installed = platforms.values.filter(\.isInstalled)
        let times = installed.compactMap(\.readAt)
        return times.count == installed.count ? times.min() : nil
    }

    // MARK: A device

    func state(of id: Device.ID) -> State {
        if let state = changing[id] { return state }
        return switch device(id)?.power {
        case .starting: .starting
        case .on: .running
        case .stopping: .stopping
        case .off, nil: .off
        }
    }

    /// Until the person tries again, or has seen it and selects something else. One about a video that isn't saved stays until it is.
    func message(of id: Device.ID) -> Message? {
        if hasHeldQuit, video(of: id) == .saving { return .text("The video isn’t saved yet, so Tug didn’t quit. If you quit now, it’s lost.") }
        if let message = messages[id], message != Self.startedAgain || state(of: id) == .running { return message }
        return unsaved.first { $0.device == id }?.message
    }

    /// It starts or stops, or its video is being saved. It can do nothing else meanwhile.
    func isBusy(_ id: Device.ID) -> Bool {
        switch state(of: id) {
        case .starting, .stopping: true
        case .off, .running: video(of: id) == .saving
        }
    }

    private func device(_ id: Device.ID) -> Device? { platforms[id.platform]?.devices?.first { $0.id == id } }

    /// Ends when the tools are done, which can take half a minute.
    func start(_ id: Device.ID) async {
        guard state(of: id) == .off else { return }
        await change(id, .starting, to: .on) { tools async throws(DeviceError) in try await tools.start(id) }
    }

    /// Saves its video first. When that fails, the device stays on until the next press: without it, the video would be gone for good.
    func stop(_ id: Device.ID) async {
        guard state(of: id) == .running, await endRecording(id), state(of: id) == .running else { return }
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
                if power == .on { justStarted.insert(id) }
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
        for id in order where !on.contains(id) { ends[id, default: 0] += 1 }
        order = order.filter(on.contains) + on.filter { !order.contains($0) }
        justStarted.formIntersection(on)
        // What a device showed before it went off says nothing about its next start.
        for display in Set(pictures.keys).union(pictureProblems.keys) where !on.contains(display.device) {
            pictures[display] = nil
            pictureProblems[display] = nil
        }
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
    var selection: Selection? {
        get { chosen }
        set {
            unansweredBeforeChoice = nil
            guard newValue != chosen else { return }
            // They have seen what was wrong there.
            if case .device(let id) = chosen { messages[id] = nil }
            select(newValue)
        }
    }

    var selectedDevice: Device? {
        guard case .device(let id) = chosen else { return nil }
        return device(id)
    }

    /// For a click on the dashboard. The window shows this device, also when it only opens now, and no search hides it in the list.
    func show(_ id: Device.ID) {
        search = ""
        isChosenOnDashboard = true
        // Not through `selection`: the person may not have seen yet what is wrong with the one from before.
        select(.device(id))
    }

    private func select(_ selection: Selection?) {
        chosen = selection
        guard case .device(let id) = selection else { return }
        lastDevice = id
        defaults.set("\(id)", forKey: Key.lastDevice)
    }

    /// The device of the last time, or one that runs if that one is off. One with a message stays: nobody has read it yet.
    private func choose() {
        guard !isChosenOnDashboard, chosen != .captures else { return }
        if case .device(let id) = chosen, message(of: id) != nil { return }
        let last = lastDevice.flatMap(device)
        if let last, order.isEmpty || order.contains(last.id) { select(.device(last.id)) } else if let first = order.first { select(.device(first)) }
    }

    // MARK: The picture

    func screen(of id: Device.ID) -> Device.Screen { screens[id] ?? .outer }
    func show(_ screen: Device.Screen, of id: Device.ID) { screens[id] = screen }

    private var display: Display? { selectedDevice.map { Display(device: $0.id, screen: screen(of: $0.id)) } }

    /// Of the selected device. The one from before stays until the new one is there.
    var picture: Picture? { display.flatMap { pictures[$0] } }
    var pictureProblem: String? { display.flatMap { pictureProblems[$0] } }
    var isTakingPicture: Bool { taking?.trigger == pictureTrigger }

    /// The window calls `takePicture` when this changes, and cancels the one before.
    var pictureTrigger: PictureTrigger {
        PictureTrigger(display: display, isRunning: display.map { state(of: $0.device) == .running } ?? false, round: pictureRound)
    }

    func takePicture() async {
        let trigger = pictureTrigger
        guard trigger.isRunning, let display = trigger.display, let tools = tools[display.device.platform] else { return }
        pictureCount += 1
        let number = pictureCount
        taking = (number, trigger)
        defer { if taking?.number == number { taking = nil } }
        pictureProblems[display] = nil
        await wait(Self.selectionPause)
        guard isWanted(trigger) else { return }

        if justStarted.contains(display.device) {
            // One that doesn't come is no reason to show nothing.
            _ = await attempt { () async throws(DeviceError) in try await tools.waitForHomeScreen(display.device) }
            guard isWanted(trigger) else { return }
            justStarted.remove(display.device)
        }
        let result = await attempt { () async throws(DeviceError) in try await tools.screenshot(of: display.device, display.screen) }
        guard isWanted(trigger) else { return }
        switch result {
        case .success(let png): pictures[display] = Picture(png: png, takenAt: now())
        case .failure(let error): pictureProblems[display] = words(for: error, display.device.platform)
        }
    }

    /// Not after the person has selected something else, or the device went off.
    private func isWanted(_ trigger: PictureTrigger) -> Bool { !Task.isCancelled && trigger == pictureTrigger }

    func takePictureAgain() { pictureRound += 1 }

    // MARK: Captures

    /// Where the captures are, or will be.
    var folder: URL { captureFolder.url }
    func isTakingScreenshot(_ id: Device.ID) -> Bool { screenshots.contains(id) }

    /// Returns when it is saved, or when the device has a message.
    func takeScreenshot(_ id: Device.ID) async {
        guard let device = device(id), state(of: id) == .running, let tools = tools[id.platform], !screenshots.contains(id) else { return }
        screenshots.insert(id)
        messages[id] = nil
        let (pressedAt, display, endsBefore) = (now(), Display(device: id, screen: screen(of: id)), ends[id])
        // In a task of its own, so it doesn't end with the window.
        await Task {
            defer { screenshots.remove(id) }
            // First, so nothing is lost when the person refuses.
            if let problem = await prepareFolder() { return messages[id] = problem }
            switch await attempt({ () async throws(DeviceError) in try await tools.screenshot(of: id, display.screen) }) {
            case .success(let png):
                if ends[id] == endsBefore { pictures[display] = Picture(png: png, takenAt: now()) }
                let name = Capture.name(of: device, at: pressedAt, in: timeZone)
                let saving = await attempt { () async throws(FolderError) in try await captureFolder.save(png, named: name, madeAt: pressedAt) }
                if case .failure(let error) = saving { messages[id] = message(for: error) }
            case .failure(let error):
                messages[id] = words(for: error, id.platform).map(Message.text)
            }
            await folderPoll.now()
        }.value
    }

    /// Makes the folder if it isn't there. macOS may ask the person now. Gives what was wrong.
    private func prepareFolder() async -> Message? {
        switch await attempt({ () async throws(FolderError) in try await captureFolder.prepare() }) {
        case .success:
            defaults.set(true, forKey: Key.hasCaptureFolder)
            return nil
        case .failure(let error):
            return message(for: error)
        }
    }

    private func message(for error: FolderError) -> Message {
        switch error {
        case .noAccess: .noAccess
        case .failed(let words): .text(words)
        }
    }

    // MARK: Videos

    func video(of id: Device.ID) -> Video? { recorders[id]?.video }
    /// Any device, also while a video starts or is saved.
    var isRecording: Bool { !recorders.isEmpty }

    /// Returns when it records, or when the device has a message.
    func startRecording(_ id: Device.ID) async {
        guard let device = device(id), state(of: id) == .running, let tools = tools[id.platform], recorders[id] == nil else { return }
        messages[id] = nil
        hasHeldQuit = false
        let screen = screen(of: id)
        // In a task of its own, so it doesn't end with the window.
        let start = Task {
            let footage = await record(device, screen, tools)
            if let footage {
                recorders[id]?.video = .running(since: footage.startedAt)
                if let longest = device.longestVideo { recorders[id]?.limit = Task { await endRecording(id, after: longest) } }
            } else {
                recorders[id] = nil
            }
            return footage
        }
        recorders[id] = Recorder(start: start)
        _ = await start.value
    }

    /// Returns when the video is in the folder, or when the device has a message.
    func stopRecording(_ id: Device.ID) async { _ = await endRecording(id) }

    /// Tries once more with a video that couldn't be saved. Returns when it is in the folder, or when the device has a message again.
    func saveAgain(_ id: Device.ID) async {
        guard recorders[id] == nil, let index = unsaved.firstIndex(where: { $0.device == id }) else { return }
        let footage = unsaved.remove(at: index).footage
        recorders[id] = Recorder(video: .saving, start: Task { footage })
        _ = await endRecording(id)
    }

    /// Whether a video is lost when Tug quits now. Tug stays only once for it: the next quit goes, unless there is a new video.
    public var holdsQuit: Bool { !hasHeldQuit && (isRecording || !unsaved.isEmpty) }

    /// For when Tug quits. Returns when all videos are saved, or after 30 seconds. False when one isn't: its device is selected then, because
    /// after the quit nobody could read why.
    public func finishRecordings() async -> Bool {
        let ids = Array(recorders.keys)
        let (results, result) = AsyncStream.makeStream(of: (id: Device.ID, isSaved: Bool).self)
        // Each for itself, so a slow one hides no other.
        for id in ids { Task { result.yield((id, await endRecording(id))) } }
        let limit = Task {
            await wait(Self.longestQuit)
            result.finish()
        }
        var ended = results.makeAsyncIterator()
        var (open, failed) = (ids.count, [Device.ID]())
        while open > 0, let next = await ended.next() {
            open -= 1
            if !next.isSaved { failed.append(next.id) }
        }
        limit.cancel()
        // One that is still starting has recorded nothing.
        let unfinished = recorders.first { $0.value.video != .starting }?.key
        guard let first = failed.first ?? unsaved.first?.device ?? unfinished else { return true }
        hasHeldQuit = true
        select(.device(first))
        return false
    }

    private func record(_ device: Device, _ screen: Device.Screen, _ tools: any DeviceTools) async -> Footage? {
        // First, so nothing is lost when the person refuses.
        if let problem = await prepareFolder() {
            messages[device.id] = problem
            return nil
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "Tug-\(UUID().uuidString)", directoryHint: .isDirectory)
        // It has its name already, for when it can't be moved.
        let file = folder.appending(path: "\(Capture.name(of: device, at: now(), in: timeZone)).\(device.id.platform == .android ? "mp4" : "mov")")
        let starting = await attempt { () async throws(DeviceError) in
            do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { throw .failed(error.localizedDescription) }
            return try await tools.startRecording(of: device.id, screen, to: file)
        }
        switch starting {
        case .success(let recording):
            return Footage(recording: recording, file: file, startedAt: now())
        case .failure(let error):
            try? FileManager.default.removeItem(at: folder)
            messages[device.id] = words(for: error, device.id.platform).map(Message.text)
            return nil
        }
    }

    /// Everything that ends a video comes here. False when it couldn't be saved. The device has a message about that.
    private func endRecording(_ id: Device.ID) async -> Bool {
        guard let recorder = recorders[id] else { return true }
        if let end = recorder.end { return await end.value }
        let end = Task {
            // Without a start, nothing is lost.
            guard let footage = await recorder.start.value else { return true }
            recorders[id]?.video = .saving
            recorders[id]?.limit?.cancel()
            let isSaved = await save(footage, of: id)
            recorders[id] = nil
            await folderPoll.now()
            return isSaved
        }
        recorders[id]?.end = end
        return await end.value
    }

    /// Android itself ends it then.
    private func endRecording(_ id: Device.ID, after longest: Duration) async {
        await wait(longest)
        guard !Task.isCancelled, await endRecording(id) else { return }
        messages[id] = .text("Before Android 14, a recording ends after 3 minutes. The video is saved.")
    }

    /// Whether a simulator started again while it records, too fast for Tug to see it off. `simctl` goes on then, and doesn't say so.
    private func hasRestarted(_ id: Device.ID) -> Bool {
        guard case .running(let since) = video(of: id), let startedAt = device(id)?.startedAt else { return false }
        return startedAt > since
    }

    /// The device went off, or started again, somewhere else. What there is of its video can still be saved.
    private func endRecordingEarly(_ id: Device.ID) async {
        let hadBegun = if case .running = video(of: id) { true } else { false }
        // An emulator didn't start again: `adb` lost it for a moment.
        if await endRecording(id), hadBegun, id.platform == .iOS { messages[id] = Self.startedAgain }
    }

    /// False when it isn't in the folder, or doesn't play there. Whatever there is of a video is kept.
    private func save(_ footage: Footage, of id: Device.ID) async -> Bool {
        let file = footage.file
        let ending = await attempt { () async throws(DeviceError) in try await footage.recording.stop() }
        let reason: String? = if case .failure(let error) = ending { words(for: error, id.platform) ?? "Cancelled" } else { nil }

        if let reason, footage.recording.staysOnDevice {
            // On this Mac is only a part of it, or nothing.
            if state(of: id) == .off { return lose(footage, of: id, "The emulator went off before Tug could copy it.") }
            return keep(footage, of: id, .videoOnEmulator(reason: reason))
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int ?? 0
        guard size > 0 else { return lose(footage, of: id, reason ?? "It’s empty.") }

        let canPlay = await plays(file)
        let moving = await attempt { () async throws(FolderError) in
            // The person may have deleted the folder meanwhile.
            try await captureFolder.prepare()
            _ = try await captureFolder.take(file, named: file.deletingPathExtension().lastPathComponent, madeAt: footage.startedAt)
        }
        switch moving {
        case .success: try? FileManager.default.removeItem(at: footage.folder)
        case .failure(.noAccess): return keep(footage, of: id, .videoElsewhere(file, reason: "macOS doesn’t let Tug save there."))
        case .failure(.failed(let words)): return keep(footage, of: id, .videoElsewhere(file, reason: words))
        }
        if !canPlay {
            messages[id] = .text(["The video is in the folder, but macOS can’t play it.", reason].compactMap { $0 }.joined(separator: " "))
        } else if reason != nil, state(of: id) == .running {
            // It said "Recording" until now. When the device is off, everyone sees why.
            messages[id] = .text("The recording ended early. The video is saved up to that point.")
        }
        return canPlay
    }

    /// For `saveAgain`. False, because it isn't saved.
    private func keep(_ footage: Footage, of id: Device.ID, _ message: Message) -> Bool {
        messages[id] = nil
        unsaved.append(Unsaved(device: id, footage: footage, message: message))
        return false
    }

    private func lose(_ footage: Footage, of id: Device.ID, _ reason: String) -> Bool {
        try? FileManager.default.removeItem(at: footage.folder)
        messages[id] = .text("The video is lost: \(reason)")
        return false
    }

    // MARK: The folder

    func moveToTrash(_ capture: Capture) async {
        switch await attempt({ () async throws(FolderError) in try await captureFolder.moveToTrash(capture.url) }) {
        case .success: break
        case .failure(.noAccess): trashProblem = "macOS doesn’t let Tug move “\(capture.url.lastPathComponent)” to the Trash."
        case .failure(.failed(let words)): trashProblem = words
        }
        await folderPoll.now()
    }

    /// Tug keeps no other list, so what the person renames or deletes in Finder changes here too.
    private func readFolder() async {
        if unsaved.contains(where: \.wasMoved) { unsaved.removeAll(where: \.wasMoved) }
        guard defaults.bool(forKey: Key.hasCaptureFolder) else { return }
        switch await attempt({ () async throws(FolderError) in try await captureFolder.captures() }) {
        case .success(let files):
            if captures != files { captures = files }
            capturesProblem = nil
        case .failure(let error):
            capturesProblem = message(for: error)
        }
    }

    // MARK: Reading

    private func turnReading() { for poll in polls.values + [folderPoll] { poll.isOn = isVisible || isRecording } }

    /// Whether the person waits for an answer in the window. The readings every 5 seconds don't count, and neither do those of the dashboard.
    var isReading: Bool { askers > 0 }

    /// The window opens.
    func opened() {
        openings += 1
        unansweredBeforeChoice = Set(tools.keys)
        isVisible = true
    }

    func closed() {
        isVisible = false
        unansweredBeforeChoice = nil
        isChosenOnDashboard = false
        // They would be old when it opens again.
        pictures = [:]
        pictureProblems = [:]
    }

    /// The window comes to the front. The person may have installed something, or started a device somewhere else.
    func cameToFront() {
        for platform in tools.keys { ask(platform) }
        Task { await folderPoll.now() }
        // One that is on its way isn't started over: on a busy Mac, one of a simulator can take 30 seconds.
        if !isTakingPicture { pictureRound += 1 }
    }

    /// For the person, who wants to see now what is there.
    public func refresh() {
        pictureRound += 1
        askers += 1
        Task {
            await readEverything()
            askers -= 1
        }
    }

    /// Returns after a reading that began after the call.
    func read() async {
        askers += 1
        await readEverything()
        askers -= 1
    }

    /// For the dashboard, which shows nothing of the folder. A look into it can make macOS ask the person something.
    func readDevices() async {
        for reading in tools.keys.map(ask) { await reading.value }
    }

    private func readEverything() async {
        await readDevices()
        await folderPoll.now()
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
        case .success(let devices):
            // One that was deleted somewhere else stays while there is something to say about it, such as that its video is lost.
            var gone = (platforms[platform]?.devices ?? []).filter { old in !devices.contains { $0.id == old.id } }
            gone.removeAll { recorders[$0.id] == nil && message(of: $0.id) == nil }
            for index in gone.indices { gone[index].power = .off }
            platforms[platform] = PlatformState(isInstalled: true, devices: devices + gone, readAt: readAt, round: round)
        case .failure(.notInstalled): platforms[platform] = PlatformState(isInstalled: false, round: round)
        case .failure(let error):
            platforms[platform]?.isInstalled = true
            platforms[platform]?.problem = words(for: error, platform)
        }
        noteWhatRuns()
        for id in recorders.keys where id.platform == platform && (state(of: id) != .running || hasRestarted(id)) {
            Task { await endRecordingEarly(id) }
        }
        // A last try, also because `adb` can lose an emulator for a moment.
        for video in unsaved where video.isOnEmulator && video.device.platform == platform && state(of: video.device) == .off {
            Task { await saveAgain(video.device) }
        }

        guard opening == openings else { return }
        unansweredBeforeChoice?.remove(platform)
        if unansweredBeforeChoice?.isEmpty == true {
            unansweredBeforeChoice = nil
            choose()
        }
    }
}
