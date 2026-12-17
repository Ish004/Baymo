import Foundation

/// Provenance and sensor context alongside raw samples, never model inputs by accident.
nonisolated struct ECGAcquisition: Codable, Equatable, Sendable {
    var protocolVersion: Int
    var generatorVersion: String
    var unit: String
    var remoteStartedAt: Date
    var receivedAt: Date
    var telemetry: [ECGTelemetrySample]
}

nonisolated struct ECGTelemetrySample: Codable, Equatable, Sendable {
    var secondsFromStart: Double
    var connected: Bool
    var contacts: [String: Bool]
    var heartbeat: Bool
    var moving: Bool
    var battery: Int
    var recording: Bool
}
