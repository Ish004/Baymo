import Foundation
import Testing
@testable import ECG

struct ECGRecordingTests {
    private func recording(_ channels: [(ECGLead, [Float])]) -> ECGRecording {
        ECGRecording(
            device: .vest,
            startDate: Date(timeIntervalSince1970: 0),
            channels: channels.map { ECGChannel(lead: $0.0, waveform: Waveform(samples: $0.1, sampleRate: 500)) }
        )
    }

    @Test func derivesTheOtherLimbLeadsFromIAndII() throws {
        let r = recording([(.i, [1, 2]), (.ii, [3, 6])])
        #expect(try #require(r.channel(.iii)).waveform.samples == [2, 4])
        #expect(try #require(r.channel(.aVR)).waveform.samples == [-2, -4])
        #expect(try #require(r.channel(.aVL)).waveform.samples == [-0.5, -1])
        #expect(try #require(r.channel(.aVF)).waveform.samples == [2.5, 5])
        #expect(r.availableLeads == [.i, .ii, .iii, .aVR, .aVL, .aVF])
    }

    @Test func derivesLeadIFromIIAndIII() throws {
        let r = recording([(.ii, [3, 6]), (.iii, [2, 4])])
        #expect(try #require(r.channel(.i)).waveform.samples == [1, 2])
    }

    @Test func aSingleLeadHasNothingToDerive() {
        let r = recording([(.i, [1, 2])])
        #expect(r.channel(.iii) == nil)
        #expect(r.availableLeads == [.i])
    }

    @Test func primaryChannelPrefersIIThenI() {
        #expect(recording([(.v1, [0]), (.i, [0]), (.ii, [0])]).primaryChannel?.lead == .ii)
        #expect(recording([(.v1, [0]), (.i, [0])]).primaryChannel?.lead == .i)
        #expect(recording([(.v5, [0])]).primaryChannel?.lead == .v5)
        #expect(recording([(.v5, [0]), (.v1, [0])]).primaryChannel?.lead == .v5)
        #expect(recording([]).primaryChannel == nil)
    }

    @Test func durationIsTheLongestChannel() {
        let r = ECGRecording(device: .vest, startDate: Date(timeIntervalSince1970: 0), channels: [
            ECGChannel(lead: .i, waveform: Waveform(samples: Array(repeating: 0, count: 1000), sampleRate: 500)),
            ECGChannel(lead: .v1, waveform: Waveform(samples: Array(repeating: 0, count: 500), sampleRate: 500)),
        ])
        #expect(r.duration == 2)
        #expect(r.endDate == Date(timeIntervalSince1970: 2))
    }

    @Test func survivesEncodingAndDecoding() throws {
        var r = recording([(.i, [0.1, 0.2]), (.v1, [-0.3, 0.4])])
        r.deviceModel = "RCBE vest v1"
        r.deviceInterpretation = DeviceInterpretation(rhythm: .sinusRhythm, heartRate: 98)
        r.electrodeContact = [.ra: true, .la: false]
        let data = try JSONEncoder().encode(r)
        #expect(try JSONDecoder().decode(ECGRecording.self, from: data) == r)
    }
}
