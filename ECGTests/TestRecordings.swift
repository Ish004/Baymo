import Foundation
@testable import ECG

let testStart = Date(timeIntervalSince1970: 1_000_000)

/// A simulated vest recording with leads I, II and V1.
func syntheticVest(
    heartRate: Double = 100,
    seconds: Double = 30,
    irregular: Bool = false,
    noise: Double = 0.01,
    loose: Set<Electrode> = [],
    contact: [Electrode: Bool]? = nil
) -> ECGRecording {
    ECGRecording(
        device: .vest,
        deviceModel: "Test vest",
        startDate: testStart,
        channels: SyntheticECGSignal.vestChannels(
            heartRate: heartRate,
            seconds: seconds,
            irregular: irregular,
            noise: noise,
            looseElectrodes: loose
        ),
        electrodeContact: contact
    )
}

/// A simulated Apple Watch recording: lead I at 512 Hz with Apple's reading.
func syntheticWatch(
    heartRate: Double = 100,
    rhythm: DeviceRhythm = .sinusRhythm,
    deviceHeartRate: Double? = nil,
    irregular: Bool = false,
    noise: Double = 0.01,
    heartbeat: Bool = true,
    seconds: Double = 30
) -> ECGRecording {
    let sampleRate = 512.0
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
        deviceModel: "Test watch",
        startDate: testStart,
        channels: [ECGChannel(lead: .i, waveform: Waveform(samples: samples, sampleRate: sampleRate))],
        deviceInterpretation: DeviceInterpretation(rhythm: rhythm, heartRate: deviceHeartRate)
    )
}
