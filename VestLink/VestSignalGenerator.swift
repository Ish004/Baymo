import Foundation

/// Synthetic morphology only. Scenarios are engineering fixtures, not diagnoses.
nonisolated struct VestSimulationSettings: Codable, Equatable, Sendable {
    var heartRate = 90.0
    var amplitude = 1.0
    var noise = 0.02
    var irregular = false
    var telemetry = VestTelemetry()

    func samples(offset: Int, count: Int, sampleRate: Int = VestProtocol.sampleRate) -> [Float] {
        var output: [Float] = []
        output.reserveCapacity(count * 3)
        for index in offset..<(offset + count) {
            let time = Double(index) / Double(sampleRate)
            let modulation = irregular ? 0.13 * sin(time * 1.7) : 0
            let phase = (time * max(30, min(220, heartRate)) / 60 + modulation).truncatingRemainder(dividingBy: 1)
            func pulse(_ centre: Double, _ width: Double, _ height: Double) -> Double {
                height * exp(-pow((phase - centre) / width, 2))
            }
            let beat = pulse(0.16, 0.035, 0.13) - pulse(0.35, 0.012, 0.18)
                + pulse(0.38, 0.009, 1.15) - pulse(0.41, 0.016, 0.3) + pulse(0.65, 0.065, 0.28)
            let artifact = telemetry.moving ? 0.35 * sin(time * 35) + 0.2 * sin(time * 2.4) : 0
            let powered = telemetry.connected && telemetry.heartbeat && telemetry.battery > 0
            for lead in 0..<3 {
                let factor = [0.8, 1.0, -0.5][lead]
                let jitter = noise * sin(Double(index * 73 + lead * 19))
                let value = powered ? amplitude * beat * factor + jitter + artifact : 0
                output.append(Float(value))
            }
        }
        return applyingFaults(to: output)
    }

    /// Zeros leads whose electrodes are off. Power, heartbeat, or an empty battery zeros the packet.
    func applyingFaults(to samples: [Float]) -> [Float] {
        let powered = telemetry.connected && telemetry.heartbeat && telemetry.battery > 0
        guard powered else { return Array(repeating: 0, count: samples.count) }
        let silent = silentLeads
        guard !silent.isEmpty else { return samples }
        var output = samples
        for index in output.indices where silent.contains(index % VestProtocol.leads.count) {
            output[index] = 0
        }
        return output
    }

    /// Lead I uses the arms, lead II the legs, and V1 the chest electrode.
    private var silentLeads: Set<Int> {
        var leads = Set<Int>()
        if telemetry.contacts["ra"] != true || telemetry.contacts["la"] != true { leads.insert(0) }
        if telemetry.contacts["ll"] != true || telemetry.contacts["rl"] != true { leads.insert(1) }
        if telemetry.contacts["v1"] != true { leads.insert(2) }
        return leads
    }
}
