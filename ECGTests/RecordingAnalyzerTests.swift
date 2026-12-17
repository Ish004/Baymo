import Foundation
import Testing
@testable import ECG

struct RecordingAnalyzerTests {
    private let analyzer = RuleBasedAnalyzer()

    private func baseline(_ heartRate: Int = 100, recording: ECGRecording? = nil) -> Baseline {
        Baseline(recordedAt: testStart, heartRate: heartRate, source: "Test", device: recording?.device ?? .vest, recording: recording)
    }

    private func result(_ recording: ECGRecording, baseline: Baseline) -> AnalysisResult {
        analyzer.result(for: recording, quality: RecordingQualityCheck.evaluate(recording), baseline: baseline)
    }

    // MARK: Device reading and heart rate (today's rules)

    @Test func sinusRhythmNearBaselineIsNoChange() {
        #expect(result(syntheticWatch(heartRate: 98, deviceHeartRate: 98), baseline: baseline()).status == .noChange)
        #expect(result(syntheticWatch(heartRate: 113, deviceHeartRate: 113), baseline: baseline()).status == .noChange)
    }

    @Test func atrialFibrillationIsAbnormal() {
        let recording = syntheticWatch(rhythm: .atrialFibrillation, deviceHeartRate: 100)
        #expect(result(recording, baseline: baseline()).status == .abnormal)
    }

    @Test(arguments: [DeviceRhythm.inconclusiveHighHeartRate, .inconclusiveLowHeartRate, .inconclusiveOther, .notSet])
    func inconclusiveIsUnsure(rhythm: DeviceRhythm) {
        #expect(result(syntheticWatch(rhythm: rhythm, deviceHeartRate: 100), baseline: baseline()).status == .unsure)
    }

    @Test(arguments: [117.0, 84.0])
    func heartRateCloseToTheThresholdIsUnsure(heartRate: Double) {
        #expect(result(syntheticWatch(heartRate: heartRate, deviceHeartRate: heartRate), baseline: baseline()).status == .unsure)
    }

    @Test(arguments: [125.0, 75.0])
    func largeHeartRateChangeIsAbnormal(heartRate: Double) {
        #expect(result(syntheticWatch(heartRate: heartRate, deviceHeartRate: heartRate), baseline: baseline()).status == .abnormal)
    }

    @Test func usesTheDetectedHeartRateWhenTheDeviceGivesNone() {
        #expect(result(syntheticWatch(heartRate: 140), baseline: baseline()).status == .abnormal)
    }

    @Test func reasonsNameTheClassificationAndHeartRate() {
        let reasons = result(syntheticWatch(heartRate: 125, deviceHeartRate: 125), baseline: baseline()).reasons
        #expect(reasons.contains("Apple Watch classification: Sinus rhythm"))
        #expect(reasons.contains("Heart rate 125 bpm vs baseline 100 bpm (+25%)"))
    }

    // MARK: Rhythm and beat shape against the baseline recording

    @Test func sameRhythmAndShapeAsTheBaselineIsNoChange() {
        let r = result(syntheticVest(heartRate: 98), baseline: baseline(100, recording: syntheticVest(heartRate: 100)))
        #expect(r.status == .noChange)
        #expect(r.reasons.contains { $0.hasPrefix("Lead II: beat shape matches the baseline") })
    }

    @Test func irregularRhythmAtTheSameRateNeedsTheDoctor() {
        let r = result(syntheticVest(heartRate: 100, irregular: true), baseline: baseline(100, recording: syntheticVest(heartRate: 100)))
        #expect(r.status.needsDoctor)
        #expect(r.reasons.contains { $0.contains("less regular than the baseline") })
    }

    @Test func aDifferentBeatShapeIsAbnormal() {
        let heart = SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500, noise: 0.01)
        let upsideDown = ECGRecording(device: .vest, startDate: testStart, channels: [
            ECGChannel(lead: .ii, waveform: Waveform(samples: heart.map { -$0 }, sampleRate: 500)),
        ])
        let r = result(upsideDown, baseline: baseline(100, recording: syntheticVest(heartRate: 100)))
        #expect(r.status == .abnormal)
        #expect(r.reasons.contains("Beat shape is very different from the baseline"))
    }

    @Test func comparesAWatchRecordingWithAVestBaselineOnLeadI() throws {
        let watch = syntheticWatch(heartRate: 100, deviceHeartRate: 100)
        let vestBaseline = baseline(100, recording: syntheticVest(heartRate: 100))
        let comparison = try #require(BaselineComparison.make(recording: watch, quality: RecordingQualityCheck.evaluate(watch), baseline: vestBaseline))
        #expect(comparison.lead == .i)
        #expect(comparison.shapeSimilarity > 0.95)
        #expect(result(watch, baseline: vestBaseline).status == .noChange)
    }

    @Test func noSharedLeadSkipsTheBaselineComparison() {
        let heart = SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500, noise: 0.01)
        let v1Only = ECGRecording(device: .vest, startDate: testStart, channels: [
            ECGChannel(lead: .v1, waveform: Waveform(samples: heart, sampleRate: 500)),
        ])
        let watchBaseline = baseline(100, recording: syntheticWatch())
        #expect(BaselineComparison.make(recording: v1Only, quality: RecordingQualityCheck.evaluate(v1Only), baseline: watchBaseline) == nil)
        #expect(result(v1Only, baseline: watchBaseline).status == .noChange)
    }

    @Test func rhythmAndShapeRulesNeedABaselineRecording() {
        let r = result(syntheticVest(heartRate: 100, irregular: true), baseline: baseline(100))
        #expect(!r.reasons.contains { $0.contains("beat shape") })
    }

    @Test func analyzeGivesTheSameResultOffTheMainActor() async {
        let recording = syntheticWatch(heartRate: 125, deviceHeartRate: 125)
        let quality = RecordingQualityCheck.evaluate(recording)
        let r = await analyzer.analyze(recording, quality: quality, baseline: baseline())
        #expect(r.status == .abnormal)
        #expect(analyzer.version == "Prototype rules 0.2")
    }
}
