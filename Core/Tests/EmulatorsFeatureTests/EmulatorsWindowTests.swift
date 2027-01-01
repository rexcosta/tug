import Shared
import SwiftUI
import Testing
import TestSupport
@testable import EmulatorsFeature

/// Nobody makes a note here.
private final class NoNotes: NoteTaking { func makeNote(text: String, files: [URL]) {} }

@MainActor @Suite struct EmulatorsWindowTests {
    private let setup = EmulatorSetup()

    private func draw(_ store: EmulatorStore) -> NSWindow {
        TestSupport.draw(EmulatorsWindow(emulators: store, notes: NoNotes()), size: NSSize(width: 1040, height: 720), isSeen: true)
    }

    /// A store that a view misses shows only when it is drawn, and then it ends Tug.
    @Test func itNeedsOnlyWhatItIsGiven() async throws {
        setup.apple.set(.on, Device.iPhone17.id)
        setup.pauses.skipped = [EmulatorSetup.selection]
        setup.defaults.set(true, forKey: "hasCaptureFolder")
        try write("a picture", to: setup.folder.appending(path: "\(Capture.name(of: .iPhone17, at: setup.clock.now)).png"))
        let store = setup.makeStore()
        let window = draw(store)
        // It looks by itself when it opens, and shows the device that runs, with its picture and its captures.
        await until { store.picture != nil && store.captures != nil }
        window.layoutIfNeeded()
        #expect(window.subtitle == "1 running" && store.selectedDevice?.name == "iPhone 17" && store.captures?.count == 1)
        store.selection = .captures
        window.layoutIfNeeded()
        store.closed()
    }

    /// Why a device didn't do what the person asked. It shows only then.
    @Test func aProblemNeedsOnlyWhatItIsGiven() async {
        let phone = Device.iPhone17.id
        setup.apple.set(.on, phone)
        setup.apple.failures = ["stop": .failed("Unable to shutdown device in current state: Busy")]
        setup.pauses.skipped = [EmulatorSetup.selection]
        let store = setup.makeStore()
        let window = draw(store)
        await until { store.selectedDevice != nil }
        await store.stop(phone)
        window.layoutIfNeeded()
        #expect(store.message(of: phone) != nil)
        store.closed()
    }

    @Test func theSetupNeedsOnlyWhatItIsGiven() {
        (setup.android.isInstalled, setup.apple.isInstalled) = (false, false)
        let store = setup.makeStore()
        #expect(store.needsSetup && draw(store).subtitle == "")
        store.closed()
    }

    /// The window of a test says that someone can see it, until the test says something else.
    @Test func itTellsTheStoreWhetherSomeoneCanSeeIt() throws {
        let store = setup.makeStore(), window = try #require(draw(store) as? SeenWindow)
        for isSeen in [true, false, true] {
            window.isSeen = isSeen
            NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
            #expect(store.isVisible == isSeen)
        }
        store.closed()
    }

    /// macOS saves the size and the place of a window under its ID.
    @Test func itsIDStays() { #expect(EmulatorsWindow.id == "emulators") }
}
