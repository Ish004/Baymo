import ActivityKit
import Foundation

/// The ECG check on the Lock Screen and in the Dynamic Island. Shared by Baymo and its Live Activity extension.
nonisolated struct CheckActivityAttributes: ActivityAttributes {
    /// Why the recording isn't running. It starts again from 0:00, or has stopped.
    nonisolated enum Pause: String, Codable, Hashable, Sendable {
        case electrode, vest, stopped
    }

    nonisolated struct ContentState: Codable, Hashable, Sendable {
        var title: String
        var message: String
        /// From this update to the end of the recording, while it's counting down. Fixed, because iOS may draw the view later.
        var countdown: ClosedRange<Date>?
        var needsAttention: Bool
        /// Shown in red as disconnected, rather than as a yellow warning.
        var pause: Pause?
        /// The ECG is saved and the check is over.
        var saved = false
        /// Baymo's own Dark mode setting. Like the app, the Live Activity is light unless the parent turned it on.
        var darkMode = false
    }

    var childName: String
}
