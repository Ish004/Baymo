import Foundation

/// Compact binary encoding of a recording for storage.
nonisolated enum ECGSignalCoder {
    static func encode(_ recording: ECGRecording) throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(recording)
    }

    static func decode(_ data: Data) throws -> ECGRecording {
        try PropertyListDecoder().decode(ECGRecording.self, from: data)
    }
}
