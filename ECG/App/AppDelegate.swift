import UIKit
import UserNotifications

/// Owns the app's state and answers reminder notifications.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Made at launch. Before the phone's first unlock the saved data can't be read, so the store starts in memory
    /// and opens it once protected data becomes available or the app becomes active.
    private(set) lazy var store = DemoStore.makeForLaunch(
        isProtectedDataAvailable: UIApplication.shared.isProtectedDataAvailable
    )

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        _ = store // opens the saved data while launching
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(retryOpeningStorage), name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        center.addObserver(self, selector: #selector(retryOpeningStorage), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(rescheduleReminders), name: UIApplication.didBecomeActiveNotification, object: nil)
        UNUserNotificationCenter.current().delegate = self
        ReminderScheduler.registerCategory()
        CheckLiveActivity.endLeftovers()
        scheduleTestReminderIfRequested()
        return true
    }

    @objc private func rescheduleReminders() {
        store.rescheduleReminders()
    }

    @objc private func retryOpeningStorage() {
        store.retryOpeningStorage()
    }

    /// `-reminderIn <seconds>` asks for permission and schedules a test reminder, for UI tests and demos.
    private func scheduleTestReminderIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-reminderIn"),
              arguments.indices.contains(flag + 1),
              let seconds = TimeInterval(arguments[flag + 1]) else { return }
        let child = store.child
        let plan = store.plan
        Task {
            guard await ReminderScheduler.requestPermission() else { return }
            await ReminderScheduler.scheduleTest(after: seconds, child: child, plan: plan)
        }
    }

    /// Show reminders as banners even while the app is open. A check warning is already on screen, so it isn't shown again.
    /// The completion-handler variants keep the system's completion call on the main thread; the `async` variants called it from a background thread, where UIKit asserts.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler(notification.request.identifier == SessionAlertNotifier.requestID ? [] : [.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        handleReminder(action: response.actionIdentifier, requestID: response.notification.request.identifier)
        completionHandler()
    }

    /// Snooze reminds again in 15 minutes without opening the app; Start or a tap opens the recording flow.
    /// A check warning only brings Baymo back to the check that is already open.
    func handleReminder(action: String, requestID: String? = nil) {
        if requestID == SessionAlertNotifier.requestID { return }
        guard store.hasCompletedSetup, store.preferences.remindersEnabled else { return }
        if requestID == "journal.daily" {
            guard store.preferences.journalRemindersEnabled != false,
                  action == UNNotificationDefaultActionIdentifier else { return }
            store.pendingJournalStart = true
            return
        }
        switch action {
        case ReminderScheduler.snoozeActionID:
            store.snooze()
            let child = store.child
            let plan = store.plan
            Task { await ReminderScheduler.scheduleSnooze(for: child, plan: plan) }
        case UNNotificationDismissActionIdentifier:
            break
        default:
            store.pendingRecordingStart = store.hasCompletedSetup
        }
    }
}
