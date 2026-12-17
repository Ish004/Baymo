import Foundation

/// Standard ECG lead names. Adapters map a device's channels onto these.
nonisolated enum ECGLead: String, Codable, CaseIterable, Identifiable, Sendable {
    case i = "I"
    case ii = "II"
    case iii = "III"
    case aVR
    case aVL
    case aVF
    case v1 = "V1"
    case v2 = "V2"
    case v3 = "V3"
    case v4 = "V4"
    case v5 = "V5"
    case v6 = "V6"

    var id: Self { self }

    /// Judged first when looking for a loose electrode.
    static let limbLeads: Set<ECGLead> = [.i, .ii, .iii]

    /// Preferred order for the quality check's best lead and the baseline comparison.
    /// `ECGRecording.primaryChannel` is a simpler rule: II, else I, else the first channel.
    static let preference: [ECGLead] = [.ii, .i, .v1, .iii, .aVF, .aVL, .aVR, .v2, .v3, .v4, .v5, .v6]
}

/// One channel of a recording: a lead and its trace.
nonisolated struct ECGChannel: Codable, Equatable, Sendable {
    var lead: ECGLead
    var waveform: Waveform
}

/// The device's own rhythm reading, when it gives one. Apple Watch does; the vest probably doesn't.
nonisolated enum DeviceRhythm: String, Codable, Sendable {
    case sinusRhythm
    case atrialFibrillation
    case inconclusiveLowHeartRate
    case inconclusiveHighHeartRate
    case inconclusivePoorReading
    case inconclusiveOther
    case notSet

    var doctorDescription: String {
        switch self {
        case .sinusRhythm: String(localized: "Sinus rhythm")
        case .atrialFibrillation: String(localized: "Atrial fibrillation")
        case .inconclusiveLowHeartRate: String(localized: "Inconclusive, low heart rate")
        case .inconclusiveHighHeartRate: String(localized: "Inconclusive, high heart rate")
        case .inconclusivePoorReading: String(localized: "Poor recording")
        case .inconclusiveOther: String(localized: "Inconclusive")
        case .notSet: String(localized: "Not classified")
        }
    }
}

/// What the device concluded itself.
nonisolated struct DeviceInterpretation: Codable, Equatable, Sendable {
    var rhythm: DeviceRhythm
    /// Beats per minute, as the device measured it.
    var heartRate: Double?
}

/// One ECG from any device or file. Everything after the adapter works with this alone.
nonisolated struct ECGRecording: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    /// What the child wore.
    var device: RecordingDevice
    /// For example "Apple Watch Series 10", "RCBE vest v1" or a file name.
    var deviceModel: String?
    var startDate: Date
    /// Only the channels the device gave. Other limb leads are derived on demand.
    var channels: [ECGChannel]
    var deviceInterpretation: DeviceInterpretation?
    /// Contact per electrode, when the device reports it.
    var electrodeContact: [Electrode: Bool]?
    /// Optional so existing saved signals decode without inventing their provenance.
    var origin: RecordingOrigin?
    /// Optional so older records still decode unchanged.
    var acquisition: ECGAcquisition?

    var duration: TimeInterval {
        channels.map(\.waveform.duration).max() ?? 0
    }

    var endDate: Date { startDate.addingTimeInterval(duration) }

    var storedLeads: [ECGLead] { channels.map(\.lead) }

    /// The stored leads plus the limb leads that can be derived, in standard order.
    var availableLeads: [ECGLead] {
        let stored = Set(storedLeads)
        let canDerive = stored.intersection(ECGLead.limbLeads).count >= 2
        return ECGLead.allCases.filter { lead in
            switch lead {
            case .i, .ii, .iii, .aVR, .aVL, .aVF: stored.contains(lead) || canDerive
            default: stored.contains(lead)
            }
        }
    }

    /// The channel the doctor's first strip shows: stored II, else stored I, else the first channel.
    /// The quality check picks its best lead with `ECGLead.preference` instead.
    var primaryChannel: ECGChannel? {
        storedChannel(.ii) ?? storedChannel(.i) ?? channels.first
    }

    /// A stored channel, or a limb lead derived from two others (Einthoven and Goldberger).
    func channel(_ lead: ECGLead) -> ECGChannel? {
        if let stored = storedChannel(lead) { return stored }
        guard let i = limbLead(.i), let ii = limbLead(.ii) else { return nil }
        let derived: Waveform? = switch lead {
        case .i: i
        case .ii: ii
        case .iii: i.combined(with: ii) { i, ii in ii - i }
        case .aVR: i.combined(with: ii) { i, ii in -(i + ii) / 2 }
        case .aVL: i.combined(with: ii) { i, ii in i - ii / 2 }
        case .aVF: i.combined(with: ii) { i, ii in ii - i / 2 }
        default: nil
        }
        return derived.map { ECGChannel(lead: lead, waveform: $0) }
    }

    private func storedChannel(_ lead: ECGLead) -> ECGChannel? {
        channels.first { $0.lead == lead }
    }

    /// Lead I or II, stored or derived from the other two limb leads.
    private func limbLead(_ lead: ECGLead) -> Waveform? {
        if let stored = storedChannel(lead) { return stored.waveform }
        switch lead {
        case .i:
            guard let ii = storedChannel(.ii)?.waveform, let iii = storedChannel(.iii)?.waveform else { return nil }
            return ii.combined(with: iii) { ii, iii in ii - iii }
        case .ii:
            guard let i = storedChannel(.i)?.waveform, let iii = storedChannel(.iii)?.waveform else { return nil }
            return i.combined(with: iii) { i, iii in i + iii }
        default:
            return nil
        }
    }
}

nonisolated extension Waveform {
    /// Combines two traces sample by sample. Uses the shorter length and this trace's sample rate.
    func combined(with other: Waveform, _ combine: (Float, Float) -> Float) -> Waveform {
        let count = min(samples.count, other.samples.count)
        var result: [Float] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            result.append(combine(samples[index], other.samples[index]))
        }
        return Waveform(samples: result, sampleRate: sampleRate)
    }
}
