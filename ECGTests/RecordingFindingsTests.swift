import Foundation
import Testing
@testable import ECG

struct RecordingFindingsTests {
    private let thresholds = AnalysisThresholds.placeholder

    private func baseline(_ heartRate: Int = 104, recording: ECGRecording? = syntheticVest(heartRate: 104)) -> Baseline {
        Baseline(recordedAt: testStart, heartRate: heartRate, source: "Test", device: .vest, recording: recording)
    }

    private func findings(_ recording: ECGRecording, baseline: Baseline) -> RecordingFindings {
        RecordingFindings.make(recording: recording, quality: RecordingQualityCheck.evaluate(recording), baseline: baseline)
    }

    /// A heart-rate series every half second, `bpm` for each (start, end) stretch and 104 elsewhere.
    private func series(until end: Double, fast: [ClosedRange<Double>]) -> [(time: Double, bpm: Double)] {
        stride(from: 0.0, through: end, by: 0.5).map { time in
            (time: time, bpm: fast.contains { $0.contains(time) } ? 150 : 104)
        }
    }

    private let range = 88.4...119.6

    // MARK: Whole recordings

    @Test func aFlatRecordingHasNoSegmentsAndStaysInRange() throws {
        let result = findings(syntheticVest(heartRate: 104), baseline: baseline())
        #expect(result.segments.isEmpty)
        let band = try #require(result.usualRange)
        #expect(abs(band.lowerBound - 88.4) < 0.001)
        #expect(abs(band.upperBound - 119.6) < 0.001)
        #expect(result.summary(childName: "Ish", status: .noChange) == "The heartbeat stayed in Ish's usual range for the whole recording.")
        #expect(result.heartRateSeries.count > 20)
    }

    @Test func aChangeInPartHasOneFasterSegmentNearTheMiddle() throws {
        let recording = try #require(SimulatedVestSource.recording(for: .changeInPart, looseElectrode: .la, restingHeartRate: 104, seconds: 60, endingAt: testStart))
        let result = findings(recording, baseline: baseline())
        let segment = try #require(result.segments.first)
        #expect(result.segments.count == 1)
        #expect(segment.direction == .faster)
        #expect(abs(segment.start - 15) <= 3)
        #expect(abs(segment.end - 45) <= 3)
        #expect(result.duration == 60)
    }

    @Test func aWholeRecordingAtADifferentRateIsThroughout() throws {
        let result = findings(syntheticVest(heartRate: 150), baseline: baseline())
        #expect(result.segments.count == 1)
        #expect(result.summary(childName: "Ish", status: .abnormal) == "Throughout the recording, the heartbeat was faster than Ish's usual range.")
    }

    @Test func noBaselineHeartRateHasNoBandAndSaysItCompared() {
        let result = findings(syntheticVest(heartRate: 150), baseline: baseline(0))
        #expect(result.usualRange == nil)
        #expect(result.segments.isEmpty)
        #expect(result.summary(childName: "Ish", status: .noChange) == "We compared this recording with Ish's hospital recording.")
    }

    @Test func theCloseUpStartsOneSecondIntoTheFirstSegment() throws {
        let recording = try #require(SimulatedVestSource.recording(for: .changeInPart, looseElectrode: .la, restingHeartRate: 104, seconds: 60, endingAt: testStart))
        let result = findings(recording, baseline: baseline())
        let closeUp = try #require(result.closeUp)
        let segment = try #require(result.segments.first)
        #expect(abs(closeUp.start - (segment.start + 1)) < 0.001)
        #expect(closeUp.sampleRate == 500)
        #expect(closeUp.samples.count == 6 * 500)
        #expect(closeUp.lead == .ii)
        #expect(!closeUp.rPeakTimes.isEmpty)
        #expect(closeUp.rPeakTimes.allSatisfy { $0 >= 0 && $0 <= 6 })
    }

    @Test func withoutSegmentsTheCloseUpStartsInTheMiddle() throws {
        let result = findings(syntheticVest(heartRate: 104), baseline: baseline())
        let closeUp = try #require(result.closeUp)
        #expect(closeUp.start == 15)
        #expect(closeUp.samples.count == 3000)
    }

    @Test func theUsualBeatComesFromTheBaselineRecording() throws {
        let result = findings(syntheticVest(heartRate: 104), baseline: baseline())
        #expect(try #require(result.usualBeat).count > 10)
        #expect(result.usualBeatSampleRate == 500)
        let without = findings(syntheticVest(heartRate: 104), baseline: baseline(recording: nil))
        #expect(without.usualBeat == nil)
        #expect(without.usualBeatSampleRate == nil)
    }

    // MARK: Segment detection

    @Test func stretchesOneSecondApartMerge() {
        // 10–16 s and 17–23 s are fast; 16.5 s is in range.
        let points = series(until: 30, fast: [10...16, 17...23])
        let segments = RecordingFindings.segments(in: points, outside: range, thresholds: thresholds)
        #expect(segments.count == 1)
        #expect(segments.first?.start == 10)
        #expect(segments.first?.end == 23)
    }

    @Test func stretchesFarApartStaySeparate() {
        let points = series(until: 40, fast: [5...12, 20...30])
        #expect(RecordingFindings.segments(in: points, outside: range, thresholds: thresholds).count == 2)
    }

    @Test func aThreeSecondStretchIsIgnored() {
        let points = series(until: 30, fast: [10...13])
        #expect(RecordingFindings.segments(in: points, outside: range, thresholds: thresholds).isEmpty)
    }

    @Test func slowerStretchesAreSlower() throws {
        let points = (0...40).map { (time: Double($0) * 0.5, bpm: 70.0) }
        let segment = try #require(RecordingFindings.segments(in: points, outside: range, thresholds: thresholds).first)
        #expect(segment.direction == .slower)
    }

    // MARK: Summary sentences

    private func made(_ segments: [RecordingFindings.Segment], duration: Double = 120) -> RecordingFindings {
        RecordingFindings(heartRateSeries: [], usualRange: range, segments: segments, duration: duration, closeUp: nil, usualBeat: nil, usualBeatSampleRate: nil)
    }

    @Test func oneSegmentNamesItsTimes() {
        let result = made([.init(start: 30, end: 60, direction: .faster)])
        #expect(result.summary(childName: "Ish", status: .abnormal) == "Between 0:30 and 1:00, the heartbeat was faster than Ish's usual range.")
    }

    @Test func severalSegmentsCountTheOthers() {
        let result = made([.init(start: 30, end: 40, direction: .slower), .init(start: 60, end: 70, direction: .faster), .init(start: 90, end: 100, direction: .faster)])
        #expect(result.summary(childName: "Ish", status: .abnormal) == "Between 0:30 and 0:40, the heartbeat was slower than Ish's usual range, and 2 more times.")
    }

    @Test func noSegmentsButAChangeSaysTheShapeWasDifferent() {
        #expect(made([]).summary(childName: "Ish", status: .unsure) == "The heartbeat's rhythm or shape was different from Ish's hospital recording.")
    }

    // MARK: Analyzer

    @Test func aChangeInPartIsAbnormal() throws {
        let recording = try #require(SimulatedVestSource.recording(for: .changeInPart, looseElectrode: .la, restingHeartRate: 104, seconds: 60, endingAt: testStart))
        let quality = RecordingQualityCheck.evaluate(recording)
        let result = RuleBasedAnalyzer().result(for: recording, quality: quality, baseline: baseline())
        #expect(result.status == .abnormal)
        #expect(result.reasons.contains { $0.contains("outside") })
    }
}

struct UrgencyLevelTests {
    @Test func statusesMapToLevels() {
        #expect(UrgencyLevel.level(for: .noChange) == .asUsual)
        #expect(UrgencyLevel.level(for: .unsure) == .contactDoctor)
        #expect(UrgencyLevel.level(for: .abnormal) == .contactDoctor)
    }

    @Test func linkedUrgentSymptomsStillEscalateAChangedECG() {
        #expect(ResultUrgency.level(status: .abnormal, diaryEntryID: nil, signs: []) == .contactDoctor)
        #expect(ResultUrgency.level(status: .abnormal, diaryEntryID: UUID(), signs: [.fainted]) == .getHelpNow)
        #expect(ResultUrgency.level(status: .noChange, diaryEntryID: UUID(), signs: [.fainted]) == .getHelpNow)
    }

    @Test func threeOutcomesWithDraftTitles() {
        #expect(UrgencyLevel.allCases == [.asUsual, .contactDoctor, .getHelpNow])
        #expect(UrgencyLevel.asUsual.title.text == "Same as usual")
        #expect(UrgencyLevel.contactDoctor.title.text == "Contact your doctor today")
        #expect(UrgencyLevel.getHelpNow.title.text == "Get help now")
        #expect(UrgencyLevel.allCases.allSatisfy { !$0.title.isApproved })
    }
}
