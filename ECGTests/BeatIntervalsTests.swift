import Foundation
import Testing
@testable import ECG

struct BeatIntervalsTests {
    /// The brief's synthetic lead: every beat is placed relative to its QRS onset q.
    /// P: a half-sine of 80 ms and 0.15 mV starting at q − PR.
    /// QRS: piecewise linear, 0 at q, −0.1 mV at q + 10 ms, +1.2 mV at q + QRS/2, −0.25 mV at q + QRS − 10 ms, 0 at q + QRS.
    /// T: a half-sine of 160 ms and 0.3 mV starting 120 ms after the QRS end. `tAfterQRS` and `tWidth` move
    /// and narrow it, for a QT that suits a fast rate.
    /// `qrsCorners` replaces the QRS corners, as (share of the QRS, mV), for other QRS shapes.
    /// `noise` is the standard deviation of Gaussian noise, in mV.
    private func beats(
        pr: Int? = 120,
        qrs: Int = 60,
        heartRate: Double = 100,
        seconds: Double = 30,
        sampleRate: Double = 500,
        noise: Double = 0,
        seed: UInt64 = 7,
        tAfterQRS: Int = 120,
        tWidth: Int = 160,
        qrsCorners: [(share: Double, mV: Double)]? = nil
    ) -> Waveform {
        let count = Int(seconds * sampleRate)
        var samples = [Double](repeating: 0, count: count)
        let qrsLength = Double(qrs) / 1000
        let corners: [(time: Double, mV: Double)] = qrsCorners?.map { ($0.share * qrsLength, $0.mV) } ?? [
            (0, 0), (0.010, -0.1), (qrsLength / 2, 1.2), (qrsLength - 0.010, -0.25), (qrsLength, 0),
        ]

        func add(from start: Double, to end: Double, _ voltage: (Double) -> Double) {
            let first = max(Int((start * sampleRate).rounded(.up)), 0)
            let last = min(Int((end * sampleRate).rounded(.down)), count - 1)
            guard first <= last else { return }
            for index in first...last {
                samples[index] += voltage(Double(index) / sampleRate - start)
            }
        }

        var onset = 0.35
        while onset - 0.3 < seconds {
            if let pr {
                let start = onset - Double(pr) / 1000
                add(from: start, to: start + 0.08) { 0.15 * sin(.pi * $0 / 0.08) }
            }
            add(from: onset, to: onset + qrsLength) { dt in
                for (a, b) in zip(corners, corners.dropFirst()) where dt <= b.time {
                    return a.mV + (b.mV - a.mV) * (dt - a.time) / (b.time - a.time)
                }
                return 0
            }
            let tStart = onset + qrsLength + Double(tAfterQRS) / 1000
            let tLength = Double(tWidth) / 1000
            add(from: tStart, to: tStart + tLength) { 0.3 * sin(.pi * $0 / tLength) }
            onset += 60 / heartRate
        }

        if noise > 0 {
            var generator = SeededGenerator(seed: seed)
            for index in samples.indices {
                // Box–Muller.
                let u1 = Double.random(in: Double.leastNonzeroMagnitude..<1, using: &generator)
                let u2 = Double.random(in: 0..<1, using: &generator)
                samples[index] += noise * sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
            }
        }
        return Waveform(samples: samples.map(Float.init), sampleRate: sampleRate)
    }

    private func recording(_ channels: [ECGChannel], device: RecordingDevice = .vest) -> ECGRecording {
        ECGRecording(device: device, startDate: testStart, channels: channels)
    }

    // MARK: Clean beats

    @Test(arguments: zip([120, 160], [60, 80]))
    func measuresPRAndQRSWithinTenMilliseconds(pr: Int, qrs: Int) throws {
        let intervals = BeatIntervals.measure(beats(pr: pr, qrs: qrs), lead: .ii)
        #expect(intervals.lead == .ii)
        let rr = try #require(intervals.rr)
        #expect(abs(rr - 600) <= 5, "RR \(rr) ms")
        let heartRate = try #require(intervals.heartRate)
        #expect(abs(heartRate - 100) <= 1, "heart rate \(heartRate)")
        let measuredPR = try #require(intervals.pr)
        #expect(abs(measuredPR - pr) <= 10, "PR \(measuredPR) ms, true \(pr) ms")
        let measuredQRS = try #require(intervals.qrs)
        #expect(abs(measuredQRS - qrs) <= 10, "QRS \(measuredQRS) ms, true \(qrs) ms")
    }

    @Test(arguments: [60, 80])
    func noPWaveGivesNoPR(qrs: Int) throws {
        let intervals = BeatIntervals.measure(beats(pr: nil, qrs: qrs), lead: .ii)
        #expect(intervals.pr == nil)
        let measuredQRS = try #require(intervals.qrs)
        #expect(abs(measuredQRS - qrs) <= 10, "QRS \(measuredQRS) ms, true \(qrs) ms")
        #expect(intervals.rr != nil)
        #expect(intervals.heartRate != nil)
    }

    // MARK: Noise

    @Test(arguments: zip([120, 160], [60, 80]))
    func noiseKeepsQRSWithinFifteenAndPRWithinFifteenOrNil(pr: Int, qrs: Int) throws {
        let intervals = BeatIntervals.measure(beats(pr: pr, qrs: qrs, noise: 0.02), lead: .ii)
        let measuredQRS = try #require(intervals.qrs)
        #expect(abs(measuredQRS - qrs) <= 15, "QRS \(measuredQRS) ms, true \(qrs) ms")
        if let measuredPR = intervals.pr {
            #expect(abs(measuredPR - pr) <= 15, "PR \(measuredPR) ms, true \(pr) ms")
        }
        let rr = try #require(intervals.rr)
        #expect(abs(rr - 600) <= 5, "RR \(rr) ms")
    }

    // MARK: Equiphasic QRS

    /// QRS shapes whose up and down waves are about the same size, as in lead I at a child's +90…+120° axis.
    /// `BeatDetector` may put the peak on either wave from beat to beat.
    private static let equiphasic: [(name: String, qrs: Int, corners: [(share: Double, mV: Double)])] = [
        ("R +0.6 / S −0.6", 60, [(0, 0), (0.35, 0.6), (0.75, -0.6), (1, 0)]),
        ("R +0.6 / S −0.55", 80, [(0, 0), (0.35, 0.6), (0.75, -0.55), (1, 0)]),
        ("q −0.5 / R +0.55", 80, [(0, 0), (0.3, -0.5), (0.7, 0.55), (1, 0)]),
    ]

    /// An equiphasic QRS must not read as two QRS complexes side by side: QRS within ±15 ms or nil, and so PR.
    @Test(arguments: 0..<3, [500.0, 512])
    func anEquiphasicQRSIsNotMeasuredWide(shape: Int, sampleRate: Double) {
        let (name, qrs, corners) = Self.equiphasic[shape]
        for (noise, seed) in [(0.0, UInt64(1)), (0.02, 1), (0.02, 2), (0.02, 3)] {
            let intervals = BeatIntervals.measure(
                beats(pr: 140, qrs: qrs, sampleRate: sampleRate, noise: noise, seed: seed, qrsCorners: corners), lead: .i
            )
            let label = "\(name), \(Int(sampleRate)) Hz, σ \(noise), seed \(seed)"
            if let measuredQRS = intervals.qrs {
                #expect(abs(measuredQRS - qrs) <= 15, "QRS \(measuredQRS) ms, true \(qrs) ms: \(label)")
            }
            if let measuredPR = intervals.pr {
                #expect(abs(measuredPR - 140) <= 15, "PR \(measuredPR) ms, true 140 ms: \(label)")
            }
        }
    }

    // MARK: Children's fast rates

    /// At 180 bpm (RR 333 ms) the −0.30…+0.40 s window holds the next beat's P and QRS. With a QT that suits
    /// the rate (T 40 ms after the QRS, 100 ms wide), every interval is still measured on this beat.
    @Test func aFastRateMeasuresEveryInterval() throws {
        let intervals = BeatIntervals.measure(beats(pr: 100, qrs: 60, heartRate: 180, tAfterQRS: 40, tWidth: 100), lead: .ii)
        let heartRate = try #require(intervals.heartRate)
        #expect(abs(heartRate - 180) <= 1, "heart rate \(heartRate)")
        let rr = try #require(intervals.rr)
        #expect(abs(rr - 333) <= 5, "RR \(rr) ms")
        let measuredPR = try #require(intervals.pr)
        #expect(abs(measuredPR - 100) <= 10, "PR \(measuredPR) ms")
        let measuredQRS = try #require(intervals.qrs)
        #expect(abs(measuredQRS - 60) <= 10, "QRS \(measuredQRS) ms")
    }

    /// With the brief's long QT at a fast rate, the previous beat's T wave covers this beat's P wave, and at
    /// 180 bpm runs into its QRS. PR must be nil, not the T wave's start; QRS must be nil or right, never wrong.
    @Test(arguments: [(140.0, 160, 80), (150, 120, 60), (180, 120, 60), (180, 160, 80)])
    func aPWaveOnThePreviousTWaveGivesNoPR(heartRate: Double, pr: Int, qrs: Int) {
        let intervals = BeatIntervals.measure(beats(pr: pr, qrs: qrs, heartRate: heartRate), lead: .ii)
        #expect(intervals.pr == nil, "PR \(intervals.pr.map(String.init) ?? "nil") ms")
        if let measuredQRS = intervals.qrs {
            #expect(abs(measuredQRS - qrs) <= 10, "QRS \(measuredQRS) ms, true \(qrs) ms")
        }
        #expect(intervals.heartRate.map { abs(Double($0) - heartRate) <= 1 } == true)
    }

    /// Above 180 bpm PR and QRS aren't reported at all, even when the waves sit clear of each other (the short
    /// T cases) and would measure. Heart rate and RR still are. At 180 bpm itself they are still measured:
    /// see `aFastRateMeasuresEveryInterval`.
    @Test(arguments: [(200.0, 90, 20, 80), (220, 120, 120, 160), (220, 90, 20, 80)])
    func aboveOneHundredEightyBpmPRAndQRSAreNotReported(heartRate trueRate: Double, pr: Int, tAfterQRS: Int, tWidth: Int) throws {
        let intervals = BeatIntervals.measure(
            beats(pr: pr, qrs: 60, heartRate: trueRate, tAfterQRS: tAfterQRS, tWidth: tWidth), lead: .ii
        )
        let heartRate = try #require(intervals.heartRate)
        #expect(abs(Double(heartRate) - trueRate) <= 1, "heart rate \(heartRate)")
        let rr = try #require(intervals.rr)
        #expect(abs(Double(rr) - 60_000 / trueRate) <= 5, "RR \(rr) ms")
        #expect(intervals.pr == nil, "PR \(intervals.pr.map(String.init) ?? "nil") ms")
        #expect(intervals.qrs == nil, "QRS \(intervals.qrs.map(String.init) ?? "nil") ms")
    }

    /// At 120 bpm the P wave sits clear of the previous T wave and is measured.
    @Test func aModeratelyFastRateMeasuresPR() throws {
        let intervals = BeatIntervals.measure(beats(pr: 120, qrs: 60, heartRate: 120), lead: .ii)
        let heartRate = try #require(intervals.heartRate)
        #expect(abs(heartRate - 120) <= 1, "heart rate \(heartRate)")
        let measuredPR = try #require(intervals.pr)
        #expect(abs(measuredPR - 120) <= 10, "PR \(measuredPR) ms")
        let measuredQRS = try #require(intervals.qrs)
        #expect(abs(measuredQRS - 60) <= 10, "QRS \(measuredQRS) ms")
    }

    // MARK: Too little signal

    @Test func fiveSecondsMeasuresNothing() {
        let intervals = BeatIntervals.measure(beats(pr: 120, qrs: 60, seconds: 5), lead: .ii)
        #expect(intervals == BeatIntervals(lead: .ii, heartRate: nil, rr: nil, pr: nil, qrs: nil))
    }

    @Test func noiseWithoutAHeartbeatMeasuresNothing() {
        let noise = Waveform(samples: SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500, noise: 0.3, heartbeat: false), sampleRate: 500)
        let intervals = BeatIntervals.measure(noise, lead: .ii)
        #expect(intervals == BeatIntervals(lead: .ii, heartRate: nil, rr: nil, pr: nil, qrs: nil))
    }

    @Test func emptyOrBrokenWaveformsMeasureNothing() {
        let heartbeat = beats().samples
        for waveform in [
            Waveform(samples: [], sampleRate: 500),
            Waveform(samples: [Float](repeating: 0, count: 15_000), sampleRate: 500),
            Waveform(samples: [Float](repeating: .nan, count: 15_000), sampleRate: 500),
            Waveform(samples: [Float](repeating: 0, count: 100), sampleRate: 0),
            Waveform(samples: heartbeat, sampleRate: .nan),
            Waveform(samples: heartbeat, sampleRate: .infinity),
            Waveform(samples: heartbeat, sampleRate: 1e-300),
            Waveform(samples: heartbeat, sampleRate: 1e20),
        ] {
            #expect(BeatIntervals.measure(waveform, lead: .i) == BeatIntervals(lead: .i, heartRate: nil, rr: nil, pr: nil, qrs: nil))
        }
        #expect(BeatIntervals.longAverageBeat(heartbeat, sampleRate: 1e20, rPeaks: [1000, 2000, 3000]) == nil)
    }

    // MARK: Choosing the lead

    @Test func anAppleWatchRecordingIsMeasuredOnLeadI() throws {
        let watch = recording([ECGChannel(lead: .i, waveform: beats(pr: 140, qrs: 70, sampleRate: 512))], device: .appleWatch)
        let intervals = try #require(BeatIntervals.measure(watch))
        #expect(intervals.lead == .i)
        let measuredPR = try #require(intervals.pr)
        #expect(abs(measuredPR - 140) <= 10, "PR \(measuredPR) ms")
        let measuredQRS = try #require(intervals.qrs)
        #expect(abs(measuredQRS - 70) <= 10, "QRS \(measuredQRS) ms")
    }

    @Test func aVestRecordingIsMeasuredOnLeadII() {
        let vest = recording([
            ECGChannel(lead: .i, waveform: beats(pr: 120, qrs: 60)),
            ECGChannel(lead: .ii, waveform: beats(pr: 160, qrs: 80)),
        ])
        #expect(BeatIntervals.measure(vest)?.lead == .ii)
    }

    @Test func aRecordingWithOnlyV1HasNothingToMeasure() {
        #expect(BeatIntervals.measure(recording([ECGChannel(lead: .v1, waveform: beats())])) == nil)
    }

    // MARK: The long average beat

    @Test func theLongAverageBeatSpansMinusPoint3ToPlusPoint4Seconds() throws {
        let waveform = beats(pr: 120, qrs: 60)
        let analysis = BeatDetector.analyze(waveform.samples, sampleRate: waveform.sampleRate)
        let average = try #require(BeatIntervals.longAverageBeat(waveform.samples, sampleRate: 500, rPeaks: analysis.rPeaks))
        #expect(average.count == 150 + 200 + 1)
        // The R peak sits 0.30 s in, at +1.2 mV.
        #expect(abs(average[150] - 1.2) < 0.05)
        #expect(average.indices.max { average[$0] < average[$1] } == 150)
    }

    @Test func theLongAverageBeatNeedsThreeWholeBeats() {
        let samples = beats().samples
        #expect(BeatIntervals.longAverageBeat(samples, sampleRate: 500, rPeaks: [1000, 2000]) == nil)
        // Peaks too close to either end have no whole window.
        #expect(BeatIntervals.longAverageBeat(samples, sampleRate: 500, rPeaks: [10, 1000, 2000, samples.count - 10]) == nil)
        #expect(BeatIntervals.longAverageBeat(samples, sampleRate: 500, rPeaks: [1000, 2000, 3000]) != nil)
    }
}
