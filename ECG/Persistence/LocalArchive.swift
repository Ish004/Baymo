import Foundation

/// A portable local export. The clinic PIN is deliberately not part of an archive.
nonisolated struct LocalArchive: Codable, Sendable {
    struct Recording: Codable, Sendable {
        let entry: RecordingEntry
        let signal: ECGRecording?
    }
    let formatVersion: Int
    let exportedAt: Date
    let profile: SavedPlan
    let recordings: [Recording]
    let diary: [DiaryEntry]
    var baselines: [PatientBaselineVersion]?
    var analyses: [ECGAnalysisAttempt]?

    func write() throws -> URL {
        let directory = URL.temporaryDirectory.appending(path: "Baymo-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "Baymo-data.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    /// Only app-owned temporary exports. Files already shared outside Baymo are untouched.
    static func removeTemporaryExports(in temporary: URL = FileManager.default.temporaryDirectory) {
        let manager = FileManager.default
        let children = (try? manager.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)) ?? []
        for url in children {
            let name = url.lastPathComponent
            let isLegacyOlaf = name.hasPrefix("Olaf-") && UUID(uuidString: String(name.dropFirst(5))) != nil
            let isBaymo = name.hasPrefix("Baymo-") && UUID(uuidString: String(name.dropFirst(6))) != nil
            if name == "ECG Export" || isLegacyOlaf || isBaymo {
                try? manager.removeItem(at: url)
            }
        }
    }
}
