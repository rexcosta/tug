import ActionsFeature
import AppKit
import RemindersFeature
import Shared
import StorageFeature
import UserNotifications

/// Owns the state of the app, because a click on a notification can arrive before there is a window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let start = Start()
    private var isQuitting = false

    /// False when Tug stays. Not for a task: Tug would hang.
    func quit() -> Bool {
        NSApp.terminate(nil)
        return isQuitting
    }

    /// macOS waits until everything is saved, also at logout.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let features = start.features else { return .terminateNow }
        isQuitting = true
        Task {
            let canQuit = await features.finish()
            // When this doesn't work, the person has to open Tug, and it then does the same.
            if !canQuit { start.folder.forgetPlan() } else if start.folder.hasPlan { try? Restart.openAfterQuitting() }
            isQuitting = canQuit
            sender.reply(toApplicationShouldTerminate: canQuit)
        }
        return .terminateLater
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The files of runs that Terminal never started, as after a crash.
        TerminalScript.removeOld(in: TerminalScript.parent, before: .now.addingTimeInterval(-3600))
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories(NotificationScheduler.categories)
        Task { await start.open() }
    }

    /// The reminders panel has to be right for whoever comes back, such as after the Mac slept.
    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await start.features?.reminders.sync() }
    }

    // A notification would not show while the app is in front.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        let id = response.notification.request.identifier
        let subject = NotificationScheduler.subject(of: response.notification.request)
        nonisolated(unsafe) let finish = completionHandler

        Task { @MainActor in
            await start.whenOpen().answer(action, id, subject)
            finish()
        }
    }
}
