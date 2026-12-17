import Foundation

/// Turns accepted Bluetooth frames into the recording Baymo already stores.
/// A missing packet is a gap in time, not a filled-in sample.
nonisolated enum VestBLECapture {
    static let leads: [ECGLead] = [.i, .ii, .iii, .aVR, .v1]

    static func recording(frames: [[Int16]], leadOffMask: UInt8, flatline: Bool, started: Date = .now) -> ECGRecording {
        let channels = leads.enumerated().map { index, lead in
            let samples = frames.map { frame -> Float in
                guard index < frame.count else { return 0 }
                return Float(frame[index]) / 1000
            }
            return ECGChannel(lead: lead, waveform: Waveform(samples: samples, sampleRate: Double(VestBLE.sampleRateHz)))
        }
        return ECGRecording(
            device: .vest,
            deviceModel: "VestSim · Bluetooth · protocol \(VestBLE.version)",
            startDate: started,
            channels: channels,
            electrodeContact: contacts(leadOffMask: leadOffMask),
            origin: .simulated
        )
    }

    /// Lead-off on I, II or III clears the limb electrodes that form that lead. V1 clears the chest electrode.
    static func contacts(leadOffMask: UInt8) -> [Electrode: Bool] {
        var contact = Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, true) })
        if leadOffMask & VestBLELead.I.maskBit != 0 {
            contact[.ra] = false
            contact[.la] = false
        }
        if leadOffMask & VestBLELead.II.maskBit != 0 {
            contact[.ra] = false
            contact[.ll] = false
        }
        if leadOffMask & VestBLELead.III.maskBit != 0 {
            contact[.la] = false
            contact[.ll] = false
        }
        if leadOffMask & VestBLELead.AVR.maskBit != 0 {
            contact[.ra] = false
        }
        if leadOffMask & VestBLELead.V1.maskBit != 0 {
            contact[.v1] = false
        }
        return contact
    }
}
