import ActivityKit
import Foundation

/// What the check's Live Activity says at each point of the recording.
nonisolated enum CheckActivityContent {
    typealias State = CheckActivityAttributes.ContentState

    /// Nil before the recording starts: the check beforehand needs the parent at the phone anyway.
    /// The countdown spans the whole recording, so the Lock Screen can show how far along it is.
    static func state(stage: SessionModel.Stage, isMoving: Bool, elapsed: Int, total: Int, childName: String, now: Date) -> State? {
        let countdown = now.addingTimeInterval(-TimeInterval(max(elapsed, 0)))...now.addingTimeInterval(TimeInterval(max(total - elapsed, 0)))
        switch stage {
        case .checking, .ready:
            return nil
        case .recording where isMoving:
            return State(title: String(localized: "\(childName) is moving"),
                         // The child's name, never a pronoun (CLAUDE.md copy rules), and short enough for two lines.
                         message: String(localized: "Help \(childName) settle. Moving can affect the ECG."),
                         countdown: countdown, needsAttention: true)
        case .recording:
            return State(title: String(localized: "Recording"),
                         message: String(localized: "Keep \(childName) calm and still."),
                         countdown: countdown, needsAttention: false)
        case .signalLost(.sensors):
            return State(title: String(localized: "Signal lost"),
                         message: String(localized: "Press the electrode back onto the skin. It restarts from 0:00."),
                         countdown: nil, needsAttention: true, pause: .electrode)
        case .signalLost(.connection):
            return State(title: String(localized: "Vest disconnected"),
                         message: String(localized: "Keep your phone next to the vest. It restarts from 0:00."),
                         countdown: nil, needsAttention: true, pause: .vest)
        case .checkingResult:
            return State(title: String(localized: "Saving the ECG"),
                         message: String(localized: "You can take the vest off now."),
                         countdown: nil, needsAttention: false)
        case .failed:
            return State(title: String(localized: "Recording stopped"),
                         message: String(localized: "Open Baymo to record again."),
                         countdown: nil, needsAttention: true, pause: .stopped)
        }
    }

    static let saved = State(title: String(localized: "ECG saved"),
                             message: String(localized: "Open Baymo to see the result."),
                             countdown: nil, needsAttention: false, saved: true)
}

/// Starts, updates and ends the check's Live Activity. One per recording screen.
@MainActor
final class CheckLiveActivity {
    private var activity: Activity<CheckActivityAttributes>?
    private var shown: CheckActivityContent.State?
    /// A finished check stays on the Lock Screen this long.
    private static let finishedFor: TimeInterval = 15 * 60

    func show(_ state: CheckActivityContent.State, childName: String, darkMode: Bool) {
        var state = state
        state.darkMode = darkMode
        let end = state.countdown?.upperBound
        if let shown, shown.title == state.title, shown.message == state.message, shown.needsAttention == state.needsAttention,
           shown.darkMode == state.darkMode,
           abs((shown.countdown?.upperBound ?? .distantPast).timeIntervalSince(end ?? .distantPast)) < 2 { return }
        shown = state
        // Stale once the countdown should have ended: Baymo was paused and hasn't finished saving.
        let content = ActivityContent(state: state, staleDate: end?.addingTimeInterval(5))
        if let activity {
            Task { await activity.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(attributes: CheckActivityAttributes(childName: childName), content: content)
        }
    }

    /// With a final state it stays on the Lock Screen for a while; without one it goes at once.
    func end(_ final: CheckActivityContent.State? = nil, darkMode: Bool = false) {
        guard let activity else { return }
        self.activity = nil
        shown = nil
        let content = final.map { final in
            var final = final
            final.darkMode = darkMode
            return ActivityContent(state: final, staleDate: nil)
        }
        let policy: ActivityUIDismissalPolicy = final == nil ? .immediate : .after(.now.addingTimeInterval(Self.finishedFor))
        Task { await activity.end(content, dismissalPolicy: policy) }
    }

    /// A check that was open when Baymo quit can't continue, so its Live Activity goes.
    static func endLeftovers() {
        for activity in Activity<CheckActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
