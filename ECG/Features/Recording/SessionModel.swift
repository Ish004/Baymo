import Foundation

/// The vest session's state: checking, recording, checking the result.
/// Pure, driven by the view: it feeds in the device's status and a tick once a second.
/// The recording is never paused. A lost signal (a loose electrode, the vest disconnecting) stops it, and it starts
/// again from 0:00 once fixed. The child moving only raises a warning that clears itself; the timer carries on.
nonisolated struct SessionModel: Equatable {
    enum Stage: Equatable {
        case checking
        case ready
        case recording
        /// The signal is lost: the recording starts again from 0:00 once it's fixed.
        case signalLost(SignalLoss)
        case checkingResult
        case failed
    }

    enum SignalLoss: Equatable {
        /// These electrodes lost contact.
        case sensors([Electrode])
        /// The vest disconnected.
        case connection
    }

    /// A signal lost this long (seconds) offers to start again.
    static let giveUpAfter = 120

    private(set) var stage = Stage.checking
    /// Healthy seconds recorded.
    private(set) var elapsed = 0
    private(set) var total: Int
    /// An external vest keeps this attempt when sensors change, and finishes when the vest does.
    var followsVest = false
    /// Seconds the signal has been lost.
    private(set) var lostFor = 0
    /// How many times a lost signal was fixed and the recording started again from 0:00.
    private(set) var restarts = 0
    /// The child is moving right now. A warning only: it never stops the recording.
    private(set) var isMoving = false

    init(total: Int) {
        self.total = total
    }

    var offersGiveUp: Bool { lostFor >= Self.giveUpAfter }

    /// The live check passed.
    mutating func checkPassed() {
        guard stage == .checking else { return }
        stage = .ready
    }

    mutating func start() {
        guard stage == .ready else { return }
        stage = .recording
        reset()
    }

    /// Back to the check, with nothing recorded.
    mutating func restart() {
        stage = .checking
        reset()
    }

    private mutating func reset() {
        elapsed = 0
        lostFor = 0
        restarts = 0
        isMoving = false
    }

    /// Checking the recording failed.
    mutating func fail() {
        stage = .failed
    }

    /// The device's latest status. Only matters while recording or after the signal was lost.
    mutating func receive(_ status: DeviceStatus) {
        switch stage {
        case .recording:
            if followsVest {
                isMoving = status.movementDetected
            } else if let loss = loss(in: status) {
                stage = .signalLost(loss)
                lostFor = 0
                elapsed = 0
                isMoving = false
            } else {
                isMoving = status.movementDetected
            }
        case .signalLost(let current):
            if let loss = loss(in: status) {
                if loss != current { stage = .signalLost(loss) }
            } else {
                // Fixed: the recording starts again from 0:00.
                stage = .recording
                elapsed = 0
                lostFor = 0
                restarts += 1
                isMoving = status.movementDetected
            }
        case .checking, .ready, .checkingResult, .failed:
            break
        }
    }

    /// The simulator changed the length of this external attempt.
    mutating func reviseTotal(_ seconds: Int) {
        guard followsVest, stage == .recording, seconds >= 1 else { return }
        total = seconds
    }

    /// The external vest finished this attempt.
    mutating func completeFromVest() {
        guard followsVest, stage == .recording else { return }
        stage = .checkingResult
    }

    /// Once a second.
    mutating func tick() {
        switch stage {
        case .recording:
            elapsed += 1
            if !followsVest, elapsed >= total { stage = .checkingResult }
        case .signalLost:
            lostFor += 1
        case .checking, .ready, .checkingResult, .failed:
            break
        }
    }

    /// Several seconds at once, after iOS paused Baymo in the background. Stops at the end of the recording.
    mutating func tick(seconds: Int) {
        for _ in 0..<max(seconds, 0) {
            guard stage != .checkingResult else { return }
            tick()
        }
    }

    /// The most important loss: the connection, then the sensors.
    private func loss(in status: DeviceStatus) -> SignalLoss? {
        if !status.isConnected { return .connection }
        let loose = (status.electrodeContact ?? [:]).filter { !$0.value }.keys.sorted { $0.number < $1.number }
        if !loose.isEmpty { return .sensors(loose) }
        return nil
    }
}
