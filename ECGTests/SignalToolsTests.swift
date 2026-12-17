import Foundation
import Testing
@testable import ECG

struct SignalToolsTests {
    private func looksLikeAHeartbeat(_ channel: ECGChannel) -> Bool {
        let beats = BeatDetector.analyze(channel.waveform.samples, sampleRate: channel.waveform.sampleRate)
        return beats.beatCount >= 10 && (beats.shapeConsistency ?? 0) >= 0.5
    }

    @Test func samplesFollowTheBeatFormula() {
        let beats = SyntheticECGSignal.beatTimes(heartRate: 90, until: 4, irregular: false)
        let samples = SyntheticECGSignal.samples(heartRate: 90, seconds: 3, sampleRate: 250)
        for index in stride(from: 0, to: samples.count, by: 7) {
            let t = Double(index) / 250
            let expected = SyntheticECGSignal.voltage(at: t, beats: beats) + 0.05 * sin(2 * .pi * 0.25 * t)
            #expect(abs(Double(samples[index]) - expected) < 1e-5)
        }
    }

    @Test func fiveMinutesAreQuickToGenerate() {
        let elapsed = ContinuousClock().measure {
            _ = SyntheticECGSignal.samples(heartRate: 100, seconds: 300, sampleRate: 500)
        }
        #expect(elapsed < .seconds(3))
    }

    @Test func cleanVestLeadsAllShowTheHeartbeat() throws {
        let channels = SyntheticECGSignal.vestChannels(heartRate: 100, seconds: 30)
        #expect(channels.map(\.lead) == [.i, .ii, .v1])
        for channel in channels {
            #expect(looksLikeAHeartbeat(channel))
            let rate = try #require(BeatDetector.analyze(channel.waveform.samples, sampleRate: 500).heartRate)
            #expect(abs(rate - 100) < 4)
        }
    }

    @Test(arguments: zip(
        [Electrode.ra, .la, .ll, .v1, .rl],
        [Set<ECGLead>([.i, .ii]), [.i, .iii], [.ii, .iii], [.v1], [.i, .ii, .iii, .v1]]
    ))
    func aLooseElectrodeSpoilsOnlyItsLeads(loose: Electrode, spoiled: Set<ECGLead>) throws {
        let recording = ECGRecording(
            device: .vest,
            startDate: .now,
            channels: SyntheticECGSignal.vestChannels(heartRate: 100, seconds: 30, looseElectrodes: [loose])
        )
        for lead in [ECGLead.i, .ii, .iii, .v1] {
            let channel = try #require(recording.channel(lead))
            #expect(looksLikeAHeartbeat(channel) == !spoiled.contains(lead), "lead \(lead.rawValue)")
        }
    }

    @Test func averageBeatSpansTheBeatWindow() throws {
        let samples = SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500, noise: 0.01)
        let analysis = BeatDetector.analyze(samples, sampleRate: 500)
        #expect(analysis.rPeaks.count == analysis.beatCount)
        // 0.1 s before the R peak to 0.15 s after, at 500 Hz.
        #expect(try #require(analysis.averageBeat).count == 126)
    }

    @Test func resamplingKeepsTheShape() {
        #expect(BeatShape.resampled([0, 1, 2], to: 5) == [0, 0.5, 1, 1.5, 2])
        let fast = BeatDetector.analyze(SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500), sampleRate: 500)
        let slow = BeatDetector.analyze(SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 250), sampleRate: 250)
        #expect(BeatShape.similarity(fast.averageBeat ?? [], slow.averageBeat ?? []) > 0.99)
    }
}
