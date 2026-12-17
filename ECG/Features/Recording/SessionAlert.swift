import UIKit
import UserNotifications

/// A warning the recording screen is showing.
nonisolated enum SessionAlert: Equatable, Sendable {
    case moving
    case electrodes
    case vestDisconnected
    case recordingStopped

    /// The warning for this point of the session. The check before recording never notifies.
    static func current(stage: SessionModel.Stage, isMoving: Bool) -> SessionAlert? {
        switch stage {
        case .recording: isMoving ? .moving : nil
        case .signalLost(.sensors): .electrodes
        case .signalLost(.connection): .vestDisconnected
        case .failed: .recordingStopped
        case .checking, .ready, .checkingResult: nil
        }
    }

    func title(childName: String) -> String {
        switch self {
        case .moving: String(localized: "\(childName) is moving")
        case .electrodes: String(localized: "An electrode isn't touching the skin")
        case .vestDisconnected: String(localized: "The vest disconnected")
        case .recordingStopped: String(localized: "The recording stopped")
        }
    }

    var body: String {
        switch self {
        case .moving: String(localized: "Movement may affect the ECG. Open Baymo to check the recording.")
        case .electrodes: String(localized: "Press it gently back into place, then open Baymo. The recording starts again from 0:00.")
        case .vestDisconnected: String(localized: "Open Baymo to reconnect the vest. The recording starts again from 0:00.")
        case .recordingStopped: String(localized: "Open Baymo to record again.")
        }
    }
}

/// One notification with sound, for a warning that has lasted 10 seconds while Baymo is off screen.
/// While the check is on screen the screen itself shows the warning, so nothing is sent.
enum SessionAlertNotifier {
    static let requestID = "session.alert"
    nonisolated static let warningSeconds: TimeInterval = 10

    /// Seconds from `now` until a warning that appeared at `since` has lasted 10 seconds. At least 1, the shortest trigger.
    nonisolated static func delay(since: Date, now: Date) -> TimeInterval {
        max(1, warningSeconds - now.timeIntervalSince(since))
    }

    /// Replaces any earlier check warning. Called as iOS suspends Baymo, so a background task holds it open until added.
    static func schedule(_ alert: SessionAlert, childName: String, after seconds: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = alert.title(childName: childName)
        content.body = alert.body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: requestID, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        )
        let application = UIApplication.shared
        let task = application.beginBackgroundTask(withName: "Check warning")
        Task {
            let center = UNUserNotificationCenter.current()
            switch await center.notificationSettings().authorizationStatus {
            case .authorized, .provisional, .ephemeral: try? await center.add(request)
            case .denied, .notDetermined: break
            @unknown default: break
            }
            if task != .invalid { application.endBackgroundTask(task) }
        }
    }

    static func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [requestID])
        center.removeDeliveredNotifications(withIdentifiers: [requestID])
    }
}
