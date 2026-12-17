import Foundation
import Testing
@testable import ECG

struct RecordingQualityCheckTests {
    // MARK: Vest

    @Test func cleanVestRecordingPasses() {
        let report = RecordingQualityCheck.evaluate(syntheticVest())
        #expect(report.failedLayer == nil)
        #expect(report.looseElectrodes.isEmpty)
        #expect(report.bestLead == .ii)
        #expect(abs((report.beats.heartRate ?? 0) - 100) < 4)
        #expect(Set(report.channelQuality.keys) == [.i, .ii, .iii, .v1])
    }

    @Test(arguments: [
        (Electrode.ra, [Electrode.ra]),
        (.la, [.la]),
        (.ll, [.ll]),
        (.v1, [.v1]),
    ])
    func aLooseElectrodeIsNamed(loose: Electrode, expected: [Electrode]) {
        let report = RecordingQualityCheck.evaluate(syntheticVest(loose: [loose]))
        #expect(report.failedLayer == .electrodes)
        #expect(report.looseElectrodes == expected)
    }

    @Test func twoLooseElectrodesNameEveryLimbElectrodeInVestOrder() {
        let report = RecordingQualityCheck.evaluate(syntheticVest(loose: [.ra, .la]))
        #expect(report.failedLayer == .electrodes)
        #expect(report.bestLead == .v1)
        #expect(report.looseElectrodes == [.ra, .la, .rl, .ll])
    }

    @Test func aLooseReferenceSpoilsEverything() {
        #expect(RecordingQualityCheck.evaluate(syntheticVest(loose: [.rl])).failedLayer == .looksLikeECG)
    }

    @Test(arguments: zip(
        [
            Set<ECGLead>([.i, .ii]),
            [.i, .iii],
            [.ii, .iii],
            [.v1],
            [.i, .ii, .v1],
            [.i, .ii, .iii],
            [.i],
            [.ii],
            [.iii],
            [],
        ],
        [
            [Electrode.ra],
            [.la],
            [.ll],
            [.v1],
            [.ra],
            [.ra, .la, .rl, .ll],
            [.ra, .la],
            [.ra, .ll],
            [.la, .ll],
            [],
        ]
    ))
    func badLeadsPointToAnElectrode(bad: Set<ECGLead>, expected: [Electrode]) {
        #expect(RecordingQualityCheck.looseElectrodes(badLeads: bad) == expected)
    }

    @Test func noisyVestDoesNotLookLikeAnECG() {
        #expect(RecordingQualityCheck.evaluate(syntheticVest(noise: 0.6)).failedLayer == .looksLikeECG)
    }

    @Test func shortVestRecordingIsNotClearEnough() {
        #expect(RecordingQualityCheck.evaluate(syntheticVest(seconds: 15)).failedLayer == .electrodes)
    }

    @Test func contactReportedByTheVestCounts() {
        let report = RecordingQualityCheck.evaluate(syntheticVest(contact: [.v1: false, .ra: true]))
        #expect(report.failedLayer == .electrodes)
        #expect(report.looseElectrodes == [.v1])
    }

    // MARK: Single channels

    @Test func flatChannelIsFlat() {
        let flat = Waveform(samples: Array(repeating: 0.01, count: 15_000), sampleRate: 500)
        #expect(RecordingQualityCheck.assess(flat).0 == .flat)
    }

    @Test func saturatedChannelIsClipped() {
        let clipped = SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500).map { min($0, 0.5) }
        #expect(RecordingQualityCheck.assess(Waveform(samples: clipped, sampleRate: 500)).0 == .clipped)
    }

    // MARK: Apple Watch

    @Test func cleanWatchRecordingPasses() {
        #expect(RecordingQualityCheck.evaluate(syntheticWatch()).failedLayer == nil)
    }

    @Test func watchNoiseDoesNotLookLikeAnECG() {
        let report = RecordingQualityCheck.evaluate(syntheticWatch(rhythm: .inconclusivePoorReading, noise: 0.4, heartbeat: false))
        #expect(report.failedLayer == .looksLikeECG)
    }

    @Test func poorWatchReadingIsNotClearEnough() {
        let report = RecordingQualityCheck.evaluate(syntheticWatch(rhythm: .inconclusivePoorReading))
        #expect(report.failedLayer == .electrodes)
        #expect(report.looseElectrodes.isEmpty)
    }

    @Test func shortWatchRecordingIsNotClearEnough() {
        #expect(RecordingQualityCheck.evaluate(syntheticWatch(seconds: 15)).failedLayer == .electrodes)
    }

    @Test func irregularRhythmStillCountsAsAHeartbeat() {
        let recording = syntheticWatch(heartRate: 150, rhythm: .atrialFibrillation, irregular: true)
        #expect(RecordingQualityCheck.evaluate(recording).failedLayer == nil)
    }
}
