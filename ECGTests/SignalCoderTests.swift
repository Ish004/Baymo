import Foundation
import Testing
@testable import ECG

struct SignalCoderTests {
    @Test func waveformStoresSamplesAsRawFloat32() throws {
        let waveform = Waveform(samples: [1.5, -2.25], sampleRate: 500)
        let json = try JSONEncoder().encode(waveform)
        let object = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        let base64 = try #require(object["samples"] as? String)
        #expect(try #require(Data(base64Encoded: base64)).count == 8)
        #expect(try JSONDecoder().decode(Waveform.self, from: json) == waveform)
    }

    @Test func fiveMinutesRoundTripExactlyAndCompactly() throws {
        let r = syntheticVest(seconds: 300)
        let data = try ECGSignalCoder.encode(r)
        #expect(try ECGSignalCoder.decode(data) == r)
        #expect(data.count < 1_900_000)
    }

    @Test func statusesHaveStableRawValues() {
        #expect(RecordingStatus.noChange.rawValue == "noChange")
        #expect(RecordingStatus(rawValue: "unsure") == .unsure)
        #expect(RecordingStatus(rawValue: "abnormal") == .abnormal)
    }
}
