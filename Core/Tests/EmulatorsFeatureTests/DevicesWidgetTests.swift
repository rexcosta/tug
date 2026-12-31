import Foundation
import Shared
import SwiftUI
import Testing
import TestSupport
@testable import EmulatorsFeature

@MainActor @Suite(.timeLimit(.minutes(1))) struct DevicesWidgetTests {
    private let setup = EmulatorSetup()
    private var android: FakeTools { setup.android }
    private var apple: FakeTools { setup.apple }
    private let mediumPhone = Device.mediumPhone.id, iPhone17 = Device.iPhone17.id, iPadMini = Device.iPadMini.id

    private final class Opened { var windows: [String] = [] }
    private let opened = Opened()

    /// With room for four devices, and the line that counts the others.
    private func draw(_ widget: DevicesWidget, height: CGFloat = 220, onOpen: @escaping () -> Void = {}) -> NSWindow {
        let window = WidgetWindow(id: EmulatorsWindow.id) { [opened] in
            opened.windows.append($0)
            onOpen()
        }
        return TestSupport.draw(widget.content.environment(\.widgetWindow, window), size: NSSize(width: 340, height: height))
    }

    // MARK: What there is to show

    @Test func withoutBothToolsItAsksForOneOfThem() async {
        (android.isInstalled, apple.isInstalled) = (false, false)
        let widget = DevicesWidget(emulators: setup.makeStore())
        #expect(widget.state == .needsTool("Android Studio or Xcode") && widget.windowID == "emulators")
        await widget.refresh()
        #expect(widget.state == .needsTool("Android Studio or Xcode") && widget.problem == nil)
        // The person installs one of them, and comes back.
        apple.isInstalled = true
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == nil)
    }

    @Test func itSaysThatThereAreNoDevicesOnlyOnceBothPlatformsAnswered() async {
        (android.list, apple.list) = ([], [])
        let store = setup.makeStore(), widget = DevicesWidget(emulators: store), gate = Gate()
        #expect(widget.state == .loading)
        android.beforeAnswer = { _ in await gate.pass() }
        let refresh = Task { await widget.refresh() }
        await until { store.gaps == [.empty(.iOS)] }
        #expect(store.gaps == [.empty(.iOS)] && widget.state == .loading)
        await gate.open()
        await refresh.value
        #expect(widget.state == .empty("There are no devices yet. Make one in Android Studio or Xcode.") && widget.problem == nil)
    }

    @Test func aPlatformThatIsMissingHasNoAnswerToWaitFor() async {
        android.isInstalled = false
        apple.list = []
        let widget = DevicesWidget(emulators: setup.makeStore())
        #expect(widget.state == .loading)
        await widget.refresh()
        #expect(widget.state == .empty("There are no devices yet. Make one in Android Studio or Xcode."))
    }

    /// `adb` can be stuck for half a minute.
    @Test func aSlowPlatformHoldsUpNoOther() async {
        let widget = DevicesWidget(emulators: setup.makeStore()), gate = Gate()
        android.beforeAnswer = { _ in await gate.pass() }
        let refresh = Task { await widget.refresh() }
        await until { widget.state == .ready }
        #expect(widget.state == .ready && android.count("devices") == 1)
        await gate.open()
        await refresh.value
    }

    // MARK: The order

    @Test func whatIsOnComesFirstAndThenTheMostLikelyDevice() async {
        setup.defaults.set("\(Device.oldPhone.id)", forKey: "lastDevice")
        apple.setStart(of: iPadMini, setup.clock.now - 7200)
        apple.setStart(of: Device.iPhoneDuo.id, setup.clock.now - 60)
        let store = setup.makeStore(), widget = DevicesWidget(emulators: store)
        await widget.refresh()
        // The one that was selected last, then by their last start, and then as in the window.
        #expect(store.byUse.map(\.name) == ["Old Phone", "iPhone Duo", "iPad mini (A17 Pro)", "Medium Phone", "iPhone 17", "iPhone 18 Pro"])

        apple.set(.starting, iPadMini)
        await widget.refresh()
        await store.start(mediumPhone)
        apple.set(.stopping, iPadMini)
        await widget.refresh()
        #expect(store.byUse.map(\.name) == ["iPad mini (A17 Pro)", "Medium Phone", "Old Phone", "iPhone Duo", "iPhone 17", "iPhone 18 Pro"])
    }

    /// Otherwise the second click of a double-click would start another one, which is under the pointer then.
    @Test func aDeviceKeepsItsPlaceWhileItStarts() async {
        apple.set(.on, iPhone17)
        let store = setup.makeStore(), widget = DevicesWidget(emulators: store)
        await widget.refresh()
        let before = store.byUse.map(\.name), starting = setup.hold("start", of: apple)
        #expect(press("Start iPad mini", in: draw(widget, height: 400)))
        await until { store.state(of: iPadMini) == .starting }
        #expect(store.byUse.map(\.name) == before && before.first == "iPhone 17" && before[1] != "iPad mini (A17 Pro)")
        await starting.open()
        await until { store.state(of: iPadMini) == .running }
        #expect(store.byUse.prefix(2).map(\.name) == ["iPhone 17", "iPad mini (A17 Pro)"])
    }

    /// At once, and not only after the next reading.
    @Test func theOrderFollowsTheSelectionInTheWindow() async {
        let store = await setup.openStore(), window = draw(DevicesWidget(emulators: store), height: 60)
        #expect(!press("iPad mini", in: window))
        store.selection = .device(iPadMini)
        window.layoutIfNeeded()
        #expect(press("iPad mini", in: window))
    }

    /// The person may have typed it there days ago.
    @Test func aSearchInTheWindowHidesNothingHere() async {
        let store = setup.makeStore(), widget = DevicesWidget(emulators: store)
        await widget.refresh()
        await store.start(mediumPhone)
        store.search = "ipad"
        #expect(store.running.isEmpty && store.byUse.count == 6 && store.byUse.first?.name == "Medium Phone")
        store.search = "no such device"
        #expect(widget.state == .ready)
    }

    // MARK: What went wrong

    /// Nobody knows then whether there are devices.
    @Test func anErrorIsNoAnswer() async {
        apple.list = []
        android.failures = ["devices": .failed("adb is stuck")]
        let widget = DevicesWidget(emulators: setup.makeStore())
        await widget.refresh()
        #expect(widget.state == .loading && widget.problem == "adb is stuck." && widget.readAt == nil)
    }

    /// The card writes more behind it.
    @Test func aProblemIsAWholeSentenceAndHidesNothing() async {
        let widget = DevicesWidget(emulators: setup.makeStore()), first = setup.clock.now
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == nil && widget.readAt == first)
        setup.clock.now += 60
        android.failures = ["devices": .failed("The device took too long to answer")]
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == "The device took too long to answer." && widget.readAt == first)
        apple.failures = ["devices": .failed("Xcode was moved.")]
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == "The device took too long to answer · Xcode was moved.")
    }

    // MARK: The rows

    /// When the window opens, Tug chooses a device that runs. Not after a click on another one.
    @Test func aClickWinsWhenTheWindowOpens() async {
        apple.set(.on, iPhone17)
        let store = setup.makeStore(), widget = DevicesWidget(emulators: store)
        await widget.refresh()
        #expect(press("Medium Phone, Off · API 36", in: draw(widget, onOpen: store.opened)) && opened.windows == ["emulators"])
        await store.read()
        #expect(store.selectedDevice?.name == "Medium Phone")
        // The next time, it chooses again.
        store.closed()
        store.opened()
        await store.read()
        #expect(store.selectedDevice?.name == "iPhone 17")
        store.closed()
    }

    /// Tug may not have chosen yet, because `adb` is stuck.
    @Test func aClickWinsWhenTheWindowIsOpen() async {
        apple.set(.on, iPhone17)
        let store = setup.makeStore(), widget = DevicesWidget(emulators: store), gate = Gate()
        await widget.refresh()
        android.beforeAnswer = { _ in await gate.pass() }
        store.opened()
        await gate.waitForArrival()
        #expect(press("Medium Phone", in: draw(widget)))
        await gate.open()
        await store.read()
        #expect(store.selectedDevice?.name == "Medium Phone")
        store.closed()
        store.opened()
        await store.read()
        #expect(store.selectedDevice?.name == "iPhone 17")
        store.closed()
    }

    /// Without this, the list there could show other devices, and none that is selected.
    @Test func aClickEndsTheSearchInTheWindow() async {
        let store = await setup.openStore()
        store.search = "ipad"
        #expect(press("Medium Phone", in: draw(DevicesWidget(emulators: store))))
        #expect(store.selectedDevice?.name == "Medium Phone" && store.groups.first?.devices.first?.name == "Medium Phone")
    }

    @Test func startAndStopHaveAButtonOfTheirOwn() async {
        let store = setup.makeStore(), widget = DevicesWidget(emulators: store)
        await widget.refresh()
        let window = draw(widget)
        #expect(!press("Stop", in: window) && press("Start Medium Phone", in: window))
        await until { store.state(of: mediumPhone) == .running }
        window.layoutIfNeeded()
        #expect(press("Stop Medium Phone", in: window))
        await until { store.state(of: mediumPhone) == .off }
        #expect(android.calls(of: mediumPhone) == ["start", "stop"] && store.selection == nil && opened.windows.isEmpty)
    }

    /// Stop saves a video first, and that takes a while too.
    @Test func aSpinnerTakesThePlaceOfTheButton() async {
        let store = await setup.openStore(with: iPhone17), window = draw(DevicesWidget(emulators: store))
        func isOnlyASpinner() -> Bool {
            window.layoutIfNeeded()
            let hasSpinner = !views(NSProgressIndicator.self, in: window.contentView).isEmpty
            return hasSpinner && !press("Stop iPhone 17", in: window) && !press("Start iPhone 17", in: window)
        }
        await store.startRecording(iPhone17)
        let saving = setup.hold("end", of: apple)
        #expect(!isOnlyASpinner() && press("Stop iPhone 17", in: window))
        await until { store.video(of: iPhone17) == .saving }
        #expect(isOnlyASpinner())

        let stopping = setup.hold("stop", of: apple)
        await saving.open()
        await until { store.state(of: iPhone17) == .stopping }
        #expect(isOnlyASpinner())
        await stopping.open()
        await until { store.state(of: iPhone17) == .off }

        let starting = setup.hold("start", of: apple)
        #expect(!isOnlyASpinner() && press("Start iPhone 17", in: window))
        await until { store.state(of: iPhone17) == .starting }
        #expect(isOnlyASpinner())
        await starting.open()
        await until { store.state(of: iPhone17) == .running }
        #expect(!isOnlyASpinner())
    }

    /// The window may be closed. So a click on another device doesn't mean that the person has read the reason.
    @Test func whyAStartFailedStaysUntilTheNextTry() async {
        android.failures = ["start": .failed("No space left")]
        let store = await setup.openStore(), window = draw(DevicesWidget(emulators: store))
        store.selection = .device(mediumPhone)
        store.closed()
        window.layoutIfNeeded()
        #expect(press("Start Medium Phone", in: window))
        await until { store.message(of: mediumPhone) != nil }
        window.layoutIfNeeded()
        #expect(press("Old Phone", in: window) && press("Medium Phone, Off · API 36, No space left", in: window))
        android.failures = [:]
        #expect(press("Start Medium Phone", in: window))
        await until { store.state(of: mediumPhone) == .running }
        window.layoutIfNeeded()
        #expect(store.message(of: mediumPhone) == nil && !press("Medium Phone, Running · API 36, ", in: window))
    }

    /// The next press stops the device anyway, so the person has to know what is lost then.
    @Test func aStopThatCantSaveTheVideoSaysSo() async {
        android.failures = ["end": .failed("adb is stuck")]
        let store = await setup.openStore(with: mediumPhone), window = draw(DevicesWidget(emulators: store))
        await store.startRecording(mediumPhone)
        window.layoutIfNeeded()
        #expect(press("Stop Medium Phone", in: window))
        await until { store.message(of: mediumPhone) != nil }
        window.layoutIfNeeded()
        let reason = "The video is still on the emulator. It’s lost when that stops, or when you quit Tug. Tug couldn’t copy it: adb is stuck"
        #expect(press("Medium Phone, Running · API 36, \(reason)", in: window) && store.state(of: mediumPhone) == .running)
    }

    // MARK: Reading

    /// The folder is in Documents: macOS can ask the person before it lets Tug look there, and holds the look until they answer.
    @Test func itLooksOnlyAtTheDevices() async throws {
        setup.defaults.set(true, forKey: "hasCaptureFolder")
        try write("a picture", to: setup.folder.appending(path: "mine.png"))
        let store = setup.makeStore()
        await DevicesWidget(emulators: store).refresh()
        #expect(store.byUse.count == 6 && store.captures == nil)
        await store.read()
        #expect(store.captures?.count == 1)
    }

    /// The window has its own readings, and a spinner for those that the person asked for there.
    @Test func theWindowDoesNotNoticeIt() async {
        let store = setup.makeStore(), gate = Gate()
        android.beforeAnswer = { _ in await gate.pass() }
        let refresh = Task { await DevicesWidget(emulators: store).refresh() }
        await gate.waitForArrival()
        #expect(!store.isReading && !store.isVisible)
        await gate.open()
        await refresh.value
        #expect(setup.pauses.lengths.isEmpty && android.count("devices") == 1)
    }

    @Test func theDashboardReadsItEveryMinute() { #expect(DevicesWidget(emulators: setup.makeStore()).refreshInterval == .seconds(60)) }

    /// What the person arranges will be saved under it.
    @Test func itsIDStays() { #expect(DevicesWidget(emulators: setup.makeStore()).id == "emulators.devices") }
}
