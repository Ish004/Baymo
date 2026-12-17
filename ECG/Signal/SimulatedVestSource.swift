import Foundation

/// The vest, simulated for the facilitator's scenario. It behaves like the most capable vest we
/// might get: it reports its status, lets the app start a recording, and returns leads I, II and V1.
/// A problem the facilitator can inject live during a recording.
enum SimulatedEvent {
    case sensorOff(Electrode)
    case childMoves
    case vestDisconnects
    case allGood
}

final class SimulatedVestSource: ECGStatusReporting, ECGRecordingControl {
    let device = RecordingDevice.vest
    let reportsHeartbeat = true

    /// Default fixture duration when a source is read without starting a session.
    nonisolated static let shortestRecording: Double = 30

    private let settings: () -> SimulationSettings
    /// Set by `startRecording`: the next status stream plays the recording instead of the check.
    private var pendingRecording = false
    private var requestedSeconds = 0.0
    private var recordedSeconds = SimulatedVestSource.shortestRecording
    private var startedAt: Date?
    /// Set when a lost signal made the recording start again: only what came after it is delivered.
    private(set) var restartedAt: Date?

    /// The active recording status stream, so a facilitator can inject problems live.
    private var recordingContinuation: AsyncStream<DeviceStatus>.Continuation?
    /// The last status the recording yielded.
    private var lastRecordingStatus: DeviceStatus?
    private var autoClear: Task<Void, Never>?
    /// How long an injected problem lasts unless "All good again" comes first.
    private let injectedProblemSeconds = 6.0

    init(settings: @escaping () -> SimulationSettings) {
        self.settings = settings
    }

    func prepare() async throws {}

    func startRecording(duration: Duration) async throws {
        requestedSeconds = duration.inSeconds
        recordedSeconds = max(duration.inSeconds, 0)
        startedAt = .now
        pendingRecording = true
        restartedAt = nil
    }

    /// The signal was lost: what was recorded is dropped. The status stream carries on, so the recording starts afresh.
    func restartRecording(duration: Duration) async throws {
        requestedSeconds = duration.inSeconds
        recordedSeconds = max(duration.inSeconds, 0)
        restartedAt = .now
    }

    func cancelRecording() async {
        autoClear?.cancel()
        recordingContinuation?.finish()
        recordingContinuation = nil
        pendingRecording = false
        startedAt = nil
        restartedAt = nil
    }

    func statusUpdates() -> AsyncStream<DeviceStatus> {
        let settings = settings()
        let steps: [(delay: Duration, status: DeviceStatus)]
        if pendingRecording {
            pendingRecording = false
            var previous = 0.0
            steps = Self.recordingTimeline(for: settings.scenario, looseElectrode: settings.looseElectrode).map { event in
                let moment = requestedSeconds * event.fraction + event.after
                defer { previous = moment }
                return (delay: Duration.seconds(max(0, moment - previous)), status: event.status)
            }
        } else {
            steps = Self.checkTimeline(for: settings.scenario, looseElectrode: settings.looseElectrode).map { step in
                (delay: settings.stepDelay * step.delay, status: step.status)
            }
        }
        let (stream, continuation) = AsyncStream.makeStream(of: DeviceStatus.self)
        let isRecordingStream = steps.first?.status.isRecording == true
        if isRecordingStream {
            recordingContinuation = continuation
            lastRecordingStatus = nil
        }
        let task = Task {
            for step in steps {
                try? await Task.sleep(for: step.delay)
                if Task.isCancelled { break }
                if isRecordingStream { lastRecordingStatus = step.status }
                continuation.yield(step.status)
            }
            // A recording stream stays open, so injected problems can still arrive.
            if !isRecordingStream { continuation.finish() }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// Injects a problem into (or clears it from) the recording in progress. Does nothing outside one.
    /// A problem clears by itself after a few seconds, so the demo carries on.
    func simulate(_ event: SimulatedEvent) {
        guard let continuation = recordingContinuation else { return }
        autoClear?.cancel()
        var status = healthyRecordingStatus
        switch event {
        case .allGood:
            continuation.yield(status)
            lastRecordingStatus = status
            return
        case .sensorOff(let electrode):
            status.electrodeContact?[electrode] = false
        case .childMoves:
            status.movementDetected = true
        case .vestDisconnects:
            status = DeviceStatus(isConnected: false, isRecording: true)
        }
        lastRecordingStatus = status
        continuation.yield(status)
        let healthy = healthyRecordingStatus
        autoClear = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.injectedProblemSeconds ?? 6))
            if Task.isCancelled { return }
            self?.lastRecordingStatus = healthy
            self?.recordingContinuation?.yield(healthy)
        }
    }

    private var healthyRecordingStatus: DeviceStatus {
        DeviceStatus(
            isConnected: true,
            electrodeContact: Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, true) }),
            heartbeatDetected: true,
            isRecording: true
        )
    }

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        let settings = settings()
        try await Task.sleep(for: settings.stepDelay)
        // After a restart, only the samples from after the fix exist: the recording starts at the fix and is a full one.
        let seconds = recordedSeconds
        let end = (restartedAt ?? startedAt)?.addingTimeInterval(seconds) ?? Date.now
        // A long recording is a lot of samples: build it off the main actor.
        return await Task.detached(priority: .userInitiated) {
            Self.recording(
                for: settings.resultScenario ?? settings.scenario,
                looseElectrode: settings.looseElectrode,
                restingHeartRate: settings.restingHeartRate,
                seconds: seconds,
                endingAt: end
            )
        }.value
    }

    /// What the live check sees, one update at a time. `delay` is in multiples of the step delay.
    nonisolated static func checkTimeline(for scenario: DemoScenario, looseElectrode: Electrode) -> [(delay: Double, status: DeviceStatus)] {
        guard scenario != .noSignal else {
            return [(delay: 1, status: DeviceStatus(isConnected: false))]
        }
        var status = DeviceStatus(isConnected: true)
        var timeline: [(delay: Double, status: DeviceStatus)] = [(delay: 1, status: status)]
        status.heartbeatDetected = scenario != .childMoving
        timeline.append((delay: 1, status: status))
        guard scenario != .childMoving else { return timeline }
        // Electrodes report in one by one, in number order.
        var contact: [Electrode: Bool] = [:]
        for electrode in Electrode.allCases.sorted(by: { $0.number < $1.number }) {
            contact[electrode] = !(scenario == .looseElectrode && electrode == looseElectrode)
            status.electrodeContact = contact
            timeline.append((delay: 1.0 / 3, status: status))
        }
        return timeline
    }

    /// What happens during a recording. Each event is at a fraction of the recording's length, plus
    /// `after` extra wall-clock seconds, so a demo pause is visible whatever the length.
    /// The vest keeps recording through every problem: the app decides to pause.
    nonisolated static func recordingTimeline(
        for scenario: DemoScenario,
        looseElectrode: Electrode
    ) -> [(fraction: Double, after: Double, status: DeviceStatus)] {
        let recording = DeviceStatus(
            isConnected: true,
            electrodeContact: Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, true) }),
            heartbeatDetected: true,
            isRecording: true
        )
        switch scenario {
        case .movementDuringRecording:
            var moving = recording
            moving.movementDetected = true
            return [(0, 0, recording), (0.4, 0, moving), (0.4, 3, recording)]
        // A lost signal stays lost until the parent taps Record Again, so the recovery screen never
        // changes under their finger. Movement is only a warning and clears by itself.
        case .signalLostDuringRecording:
            var lost = recording
            lost.electrodeContact?[looseElectrode] = false
            return [(0, 0, recording), (0.4, 0, lost)]
        case .vestDisconnectedDuringRecording:
            let disconnected = DeviceStatus(isConnected: false, isRecording: true)
            return [(0, 0, recording), (0.4, 0, disconnected)]
        case .normal, .noSignal, .childMoving, .looseElectrode, .changeInPart, .abnormal, .unsure:
            return [(0, 0, recording)]
        }
    }

    /// The synthetic recording the vest returns for a scenario. Nil when the vest isn't found.
    nonisolated static func recording(
        for scenario: DemoScenario,
        looseElectrode: Electrode,
        restingHeartRate: Double,
        seconds: Double = shortestRecording,
        endingAt end: Date
    ) -> ECGRecording? {
        var heartRate = restingHeartRate - 2
        var irregular = false
        var noise = 0.01
        var loose: Set<Electrode> = []
        switch scenario {
        case .noSignal:
            return nil
        case .normal, .movementDuringRecording, .signalLostDuringRecording, .vestDisconnectedDuringRecording:
            break
        case .changeInPart:
            return changeInPartRecording(restingHeartRate: restingHeartRate, seconds: seconds, endingAt: end)
        case .childMoving:
            noise = SyntheticECGSignal.looseElectrodeNoise
        case .looseElectrode:
            loose = [looseElectrode]
        case .abnormal:
            heartRate = 150
            irregular = true
        case .unsure:
            heartRate = restingHeartRate * 1.17
        }
        return ECGRecording(
            device: .vest,
            deviceModel: String(localized: "Simulated vest"),
            startDate: end.addingTimeInterval(-seconds),
            channels: SyntheticECGSignal.vestChannels(
                heartRate: heartRate,
                seconds: seconds,
                irregular: irregular,
                noise: noise,
                looseElectrodes: loose
            )
        )
    }

    /// The resting rate, except for a faster, slightly irregular stretch from 25% to 75% at 1.5 times it.
    private nonisolated static func changeInPartRecording(restingHeartRate: Double, seconds: Double, endingAt end: Date) -> ECGRecording {
        let rate = restingHeartRate - 2
        let pieces = [
            SyntheticECGSignal.Piece(seconds: seconds * 0.25, heartRate: rate, jitter: nil),
            SyntheticECGSignal.Piece(seconds: seconds * 0.5, heartRate: rate * 1.5, jitter: 0.1),
            SyntheticECGSignal.Piece(seconds: seconds * 0.25, heartRate: rate, jitter: nil),
        ]
        return ECGRecording(
            device: .vest,
            deviceModel: String(localized: "Simulated vest"),
            startDate: end.addingTimeInterval(-seconds),
            channels: SyntheticECGSignal.vestChannels(pieces: pieces)
        )
    }
}
