import Foundation

/// Any device or file an ECG comes from. A new device needs only its own adapter;
/// the screens, the signal check and the analysis stay the same.
protocol ECGSource: AnyObject {
    /// What the child wears.
    var device: RecordingDevice { get }
    /// Permissions, pairing, connecting. Throws `ECGSourceError`.
    /// The first call of every attempt (live check, recording, fetching), so it must be idempotent.
    func prepare() async throws
    /// Waits for the first recording that starts after `date`. Nil if none arrives within `timeout`.
    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording?
}

/// Optional: the device reports its state live. The flow then shows the live check.
protocol ECGStatusReporting: ECGSource {
    /// Whether `DeviceStatus.heartbeatDetected` is reported, so the live check can show that row.
    var reportsHeartbeat: Bool { get }
    /// Whether `DeviceStatus.electrodeContact` is reported. The physical belt has no lead-off map.
    var reportsElectrodeContact: Bool { get }
    func statusUpdates() -> AsyncStream<DeviceStatus>
}

extension ECGStatusReporting {
    var reportsElectrodeContact: Bool { true }
}

/// Optional: the app starts the recording. The flow then shows the countdown.
protocol ECGRecordingControl: ECGSource {
    func startRecording(duration: Duration) async throws
    /// A lost signal stopped the recording and it is fixed: drop what was recorded and start again from the beginning.
    func restartRecording(duration: Duration) async throws
    func cancelRecording() async
}

extension ECGRecordingControl {
    func cancelRecording() async {}
    func restartRecording(duration: Duration) async throws {
        try await startRecording(duration: duration)
    }
}

/// Optional: the parent picks a file and the app reads it. The flow then offers "Choose another file".
protocol ECGFileChoosing: ECGSource {
    /// Setting a new file drops anything read from the old one.
    var chosenFile: URL? { get set }
}

nonisolated struct DeviceStatus: Equatable, Sendable {
    var isConnected = false
    var electrodeContact: [Electrode: Bool]?
    var heartbeatDetected: Bool?
    /// True while the device records. A device may report false at the natural end of the requested
    /// duration; the app treats a stop as "signal lost" only when it comes before the last second
    /// of the countdown.
    var isRecording = false
    var movementDetected = false
    /// 1–100 when the vest reports a battery. Nil hides the line, including a reported 0.
    var batteryPercent: Int? = nil
}

nonisolated struct SourceCapabilities: Equatable, Sendable {
    var reportsStatus: Bool
    var controlsRecording: Bool
    var choosesFile = false
}

extension ECGSource {
    var capabilities: SourceCapabilities {
        SourceCapabilities(
            reportsStatus: self is any ECGStatusReporting,
            controlsRecording: self is any ECGRecordingControl,
            choosesFile: self is any ECGFileChoosing
        )
    }
}

nonisolated enum ECGSourceError: LocalizedError {
    case healthUnavailable
    case deviceNotFound
    case noFileChosen
    case unreadableFile(String)

    var errorDescription: String? {
        switch self {
        case .healthUnavailable: String(localized: "Health isn't available on this device.")
        case .deviceNotFound: String(localized: "The device wasn't found.")
        case .noFileChosen: String(localized: "No file chosen. Choose an ECG file to continue.")
        case .unreadableFile(let reason): reason
        }
    }
}

/// Where a device's recordings come from. Picked per device in the facilitator panel.
enum SourceMode: String, CaseIterable, Identifiable {
    case real
    case simulated
    case file

    var id: Self { self }

    func title(for device: RecordingDevice) -> String {
        switch self {
        case .real: device == .appleWatch ? String(localized: "Health") : String(localized: "Real")
        case .simulated: String(localized: "Simulated")
        case .file: String(localized: "From file")
        }
    }

    /// The vest has no real adapter yet.
    static func available(for device: RecordingDevice) -> [SourceMode] {
        switch device {
        case .vest: [.simulated]
        case .appleWatch: [.real, .simulated, .file]
        case .otherDevice: [.file]
        }
    }

    /// Health has no Apple Watch ECGs on the Simulator.
    static func platformDefault(for device: RecordingDevice) -> SourceMode {
        switch device {
        case .vest:
            return .simulated
        case .appleWatch:
            #if targetEnvironment(simulator)
            return .simulated
            #else
            return .real
            #endif
        case .otherDevice:
            return .file
        }
    }
}

/// What the simulators read from the facilitator panel. Read on every call, so a scenario that
/// has played out takes effect at once.
nonisolated struct SimulationSettings: Sendable {
    var scenario: DemoScenario = .normal
    var resultScenario: DemoScenario?
    var looseElectrode: Electrode = .la
    /// The child's heart rate on a normal day.
    var restingHeartRate: Double = 104
    /// Pause between simulated steps.
    var stepDelay: Duration = .seconds(1)
}

nonisolated extension Duration {
    var inSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
