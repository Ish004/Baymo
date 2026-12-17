import Foundation

/// How usable one channel is.
nonisolated enum ChannelQuality: Equatable, Sendable {
    case usable
    /// Almost no signal: the electrode is probably off the skin.
    case flat
    /// The signal sits at its limits: the amplifier is saturated.
    case clipped
    /// No regular heartbeat: movement or a loose electrode.
    case noisy
}

nonisolated struct QualityReport: Sendable {
    /// The first step that failed, or nil when the recording can be analysed.
    var failedLayer: SignalLayer?
    /// Electrodes that seem to be off the skin, in the order they're numbered on the vest.
    var looseElectrodes: [Electrode]
    var channelQuality: [ECGLead: ChannelQuality]
    /// The usable lead the beats come from.
    var bestLead: ECGLead?
    var beats: BeatAnalysis
    /// The recording's length in seconds.
    var duration: TimeInterval

    var isTooShort: Bool { duration < RecordingQualityCheck.minimumDuration }
}

/// The PRD's three-step signal check, for a recording from any device.
/// Whether a recording arrived at all is up to the source; this checks the signal itself.
nonisolated enum RecordingQualityCheck {
    static let minimumBeats = 10
    static let minimumShapeConsistency = 0.5
    static let plausibleHeartRate = 40.0...250.0
    static let minimumDuration: TimeInterval = 25
    /// Peak-to-peak below this, in mV, counts as flat.
    static let flatPeakToPeak: Float = 0.05
    /// More samples than this at the very top or bottom counts as clipped.
    static let clippedFraction = 0.01

    static func evaluate(_ recording: ECGRecording) -> QualityReport {
        var quality: [ECGLead: ChannelQuality] = [:]
        var analyses: [ECGLead: BeatAnalysis] = [:]
        for lead in judgedLeads(of: recording) {
            guard let channel = recording.channel(lead) else { continue }
            let (channelQuality, beats) = assess(channel.waveform)
            quality[lead] = channelQuality
            analyses[lead] = beats
        }

        let bestLead = ECGLead.preference.first { quality[$0] == .usable }
        let fallbackBeats = recording.primaryChannel.flatMap { analyses[$0.lead] } ?? .empty
        guard let bestLead else {
            return QualityReport(failedLayer: .looksLikeECG, looseElectrodes: [], channelQuality: quality, bestLead: nil, beats: fallbackBeats, duration: recording.duration)
        }

        let badLeads = Set(quality.filter { $0.value != .usable }.keys)
        var loose = recording.device == .vest ? looseElectrodes(badLeads: badLeads) : []
        for (electrode, touching) in recording.electrodeContact ?? [:] where !touching && !loose.contains(electrode) {
            loose.append(electrode)
        }
        loose.sort { $0.number < $1.number }

        let clearEnough = badLeads.isEmpty
            && loose.isEmpty
            && recording.duration >= minimumDuration
            && recording.deviceInterpretation?.rhythm != .inconclusivePoorReading
        return QualityReport(
            failedLayer: clearEnough ? nil : .electrodes,
            looseElectrodes: loose,
            channelQuality: quality,
            bestLead: bestLead,
            beats: analyses[bestLead] ?? fallbackBeats,
            duration: recording.duration
        )
    }

    /// The stored leads, plus the limb leads that can be derived: III shows whether LA or LL is loose.
    static func judgedLeads(of recording: ECGRecording) -> [ECGLead] {
        var leads = recording.storedLeads
        for lead in [ECGLead.i, .ii, .iii] where !leads.contains(lead) && recording.channel(lead) != nil {
            leads.append(lead)
        }
        return leads
    }

    static func assess(_ waveform: Waveform) -> (ChannelQuality, BeatAnalysis) {
        let samples = waveform.samples
        guard let low = samples.min(), let high = samples.max(), high - low >= flatPeakToPeak else {
            return (.flat, .empty)
        }
        let atLimits = samples.reduce(0) { count, sample in
            count + (sample >= high - 1e-4 || sample <= low + 1e-4 ? 1 : 0)
        }
        if Double(atLimits) / Double(samples.count) > clippedFraction {
            return (.clipped, .empty)
        }
        let beats = BeatDetector.analyze(samples, sampleRate: waveform.sampleRate)
        let looksLikeHeartbeat = beats.beatCount >= minimumBeats
            && (beats.shapeConsistency ?? 0) >= minimumShapeConsistency
            && beats.heartRate.map(plausibleHeartRate.contains) == true
        return (looksLikeHeartbeat ? .usable : .noisy, beats)
    }

    /// Which electrode is off the skin, from the leads that are bad. Limb leads are judged first,
    /// because V1 is measured against the average of RA, LA and LL and suffers whenever one is loose.
    static func looseElectrodes(badLeads: Set<ECGLead>) -> [Electrode] {
        let limb = badLeads.intersection(ECGLead.limbLeads)
        if limb.isEmpty { return badLeads.contains(.v1) ? [.v1] : [] }
        if limb == [.i, .ii] { return [.ra] }
        if limb == [.i, .iii] { return [.la] }
        if limb == [.ii, .iii] { return [.ll] }
        if limb == [.i] { return [.ra, .la] }
        if limb == [.ii] { return [.ra, .ll] }
        if limb == [.iii] { return [.la, .ll] }
        // All three: the reference, the vest not on, or more than one loose.
        return [.ra, .la, .rl, .ll]
    }
}
