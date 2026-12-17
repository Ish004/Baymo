import Foundation

/// Fakes an Apple Watch ECG for the facilitator's scenario, so the real checks run on the Simulator too.
final class SimulatedWatchSource: ECGSource {
    let device = RecordingDevice.appleWatch
    private let settings: () -> SimulationSettings

    init(settings: @escaping () -> SimulationSettings) {
        self.settings = settings
    }

    func prepare() async throws {}

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        let settings = settings()
        try await Task.sleep(for: settings.stepDelay * 2)
        return await Task.detached(priority: .userInitiated) {
            Self.recording(for: settings.scenario, restingHeartRate: settings.restingHeartRate, endingAt: .now)
        }.value
    }

    nonisolated static func recording(for scenario: DemoScenario, restingHeartRate: Double, endingAt end: Date) -> ECGRecording? {
        let heartRate: Double
        var rhythm = DeviceRhythm.sinusRhythm
        var irregular = false
        var noise = 0.01
        var heartbeat = true

        switch scenario {
        case .noSignal:
            return nil
        case .normal:
            heartRate = restingHeartRate - 2
        case .childMoving:
            heartRate = restingHeartRate
            heartbeat = false
            noise = 0.4
            rhythm = .inconclusivePoorReading
        case .looseElectrode, .movementDuringRecording, .signalLostDuringRecording, .vestDisconnectedDuringRecording:
            heartRate = restingHeartRate
            noise = 0.05
            rhythm = .inconclusivePoorReading
        case .abnormal:
            heartRate = 150
            irregular = true
            rhythm = .atrialFibrillation
        case .unsure, .changeInPart:
            heartRate = restingHeartRate * 1.17
        }

        let sampleRate = 512.0
        let seconds = 30.0
        let samples = SyntheticECGSignal.samples(
            heartRate: heartRate,
            seconds: seconds,
            sampleRate: sampleRate,
            irregular: irregular,
            noise: noise,
            heartbeat: heartbeat
        )
        return ECGRecording(
            device: .appleWatch,
            deviceModel: String(localized: "Simulated Apple Watch"),
            startDate: end.addingTimeInterval(-seconds),
            channels: [ECGChannel(lead: .i, waveform: Waveform(samples: samples, sampleRate: sampleRate))],
            deviceInterpretation: DeviceInterpretation(rhythm: rhythm, heartRate: heartbeat ? heartRate : nil)
        )
    }
}
