import Shared
import SwiftUI
import Testing
import TestSupport
@testable import ComputerFeature

private let udid = "4A1B2C3D-5E6F-4A7B-8C9D-0E1F2A3B4C5D"

/// Half a second after the one before, on a Mac with 32 GB. Xcode, a simulator, a program from a shell, and two that are too small for a row.
private func look(_ number: Int, pressure: MemoryPressure = .normal) -> Reading {
    reading(at: Double(number) / 2, [
        program(400, "/Applications/Xcode.app/Contents/MacOS/Xcode", memory: 3 * GB), program(50, "/x/launchd_sim", memory: 2 * GB),
        program(900, "/bin/zsh"), program(901, "/usr/local/bin/node", parent: 900, memory: GB), program(700, "/usr/libexec/trustd"),
    ], dock: [400], machine: Machine(
        memory: 32 * GB, appMemory: 16 * GB, wired: 4 * GB, compressed: 2 * GB, swapUsed: 0, pressure: pressure, busyTicks: UInt64(number * 60),
        idleTicks: UInt64(number * 440), cores: 10
    ), launches: [
        50: Launch(arguments: ["launchd_sim"], environment: ["SIMULATOR_UDID": udid, "SIMULATOR_DEVICE_NAME": "iPhone 18 Pro"]),
    ])
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct ComputerWidgetTests {
    private final class Opened { var windows: [String] = [] }
    private let opened = Opened()

    private func makeSetup(_ readings: Reading...) -> ComputerSetup {
        let setup = ComputerSetup(readings)
        setup.pauses.skipped = [ComputerStore.firstPause]
        return setup
    }

    /// As wide as the narrowest card, and as high as the room in it.
    private func draw(_ widget: ComputerWidget, height: CGFloat = 226) -> NSWindow {
        let window = WidgetWindow(id: ComputerWindow.id) { [opened] in opened.windows.append($0) }
        return TestSupport.draw(widget.content.environment(\.widgetWindow, window), size: NSSize(width: 292, height: height))
    }

    // MARK: What it shows

    @Test func itWaitsForTheFirstLook() async {
        let setup = makeSetup(look(0), look(1)), widget = ComputerWidget(computer: setup.makeStore())
        #expect(widget.state == .loading && widget.problem == nil && widget.readAt == nil)
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == nil && widget.readAt == setup.clock.now)
    }

    @Test func theNumbersComeBeforeWhatUsesTheMemory() async throws {
        let setup = makeSetup(look(0), look(1)), widget = ComputerWidget(computer: setup.makeStore())
        await widget.refresh()
        let texts = Array(spoken(in: draw(widget)).dropFirst())
        func place(_ text: String) throws -> Int { try #require(texts.firstIndex { $0.contains(text) }, "\(text) is missing in \(texts)") }
        // 22 GB are in use.
        let free = (10.0).formatted(.number.precision(.fractionLength(1)))
        let places = try [place("\(free) of 32 GB free"), place("12% busy"), place("Xcode"), place("iPhone 18 Pro"), place("node")]
        #expect(places == places.sorted())
        for text in ["System", "Other programs", "short", "out"] { #expect(!texts.contains { $0.contains(text) }, "\(text)") }
    }

    /// In words too: a color alone says nothing to some people.
    @Test(arguments: [(MemoryPressure.warning, "Getting short"), (.critical, "Nearly out")])
    func itSaysWhenMemoryGetsShort(_ pressure: MemoryPressure, _ words: String) async {
        let setup = makeSetup(look(0), look(1, pressure: pressure)), widget = ComputerWidget(computer: setup.makeStore())
        await widget.refresh()
        // This is room for the three lines of the numbers and for the three rows.
        let texts = spoken(in: draw(widget, height: 145))
        #expect(texts.contains { $0.contains(words) } && texts.contains { $0.contains("node") } && !texts.contains { $0.contains("more") })
    }

    // MARK: Clicks

    @Test func aClickShowsTheRowInTheWindow() async {
        let setup = makeSetup(look(0), look(1)), store = setup.makeStore(), widget = ComputerWidget(computer: store)
        await widget.refresh()
        #expect(press("iPhone 18 Pro", in: draw(widget)) && opened.windows == ["computer"] && store.selection == .row(.simulator(udid)))
    }

    /// With room for one row.
    @Test func theOthersAreInTheWindow() async {
        let setup = makeSetup(look(0), look(1)), store = setup.makeStore(), widget = ComputerWidget(computer: store)
        await widget.refresh()
        #expect(press("2 more", in: draw(widget, height: 110)) && opened.windows == ["computer"] && store.selection == .mac)
    }

    // MARK: When macOS gives no numbers

    @Test func itSaysWhyThereAreNone() async {
        func nothing(at time: Double) -> Reading { reading(at: time, [], machine: nil) }
        let setup = makeSetup(nothing(at: 0), look(20), look(21), nothing(at: 20))
        let widget = ComputerWidget(computer: setup.makeStore())
        await widget.refresh()
        #expect(widget.state == .loading && widget.problem == "macOS gave no numbers for this Mac." && widget.readAt == nil)
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == nil)
        // What it had stays.
        let first = setup.clock.now
        setup.clock.now += 10
        await widget.refresh()
        #expect(widget.state == .ready && widget.problem == "macOS gave no numbers for this Mac." && widget.readAt == first)
    }

    // MARK: The card

    @Test func itLooksEveryTenSeconds() {
        let widget = ComputerWidget(computer: makeSetup().makeStore())
        #expect(widget.refreshInterval == .seconds(10) && widget.isQuick && widget.windowID == ComputerWindow.id)
        #expect(widget.title == "Computer" && widget.symbol == "desktopcomputer")
    }

    /// What the person arranges will be saved under it.
    @Test func itsIDStays() { #expect(ComputerWidget(computer: makeSetup().makeStore()).id == "computer.mac") }
}
