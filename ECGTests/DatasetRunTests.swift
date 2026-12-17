import Foundation
import Testing
@testable import ECG

struct DatasetRunHelperTests {
    @Test func commentsAreReadAsKeysAndValues() {
        let found = DatasetRun.comments(in: "# sampleRate=500\n# icd10=Q21.0;I34.0\nI\n0.1\n")
        #expect(found == ["sampleRate": "500", "icd10": "Q21.0;I34.0"])
    }

    @Test func laterRecordsPairWithTheFirstOfTheirPatient() {
        let pairs = DatasetRun.baselinePairs([
            ("P1_E02.csv", "P1"), ("P1_E01.csv", "P1"), ("P2_E01.csv", "P2"), ("P1_E03.csv", "P1"),
        ])
        #expect(pairs.count == 2)
        #expect(pairs.map(\.baseline) == ["P1_E01.csv", "P1_E01.csv"])
        #expect(pairs.map(\.later).sorted() == ["P1_E02.csv", "P1_E03.csv"])
    }

    @Test func aRunWritesOneRowPerFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["P1_E01.csv", "P1_E02.csv"] {
            let text = "# patient=P1\n" + ECGCSVWriter.csv(for: syntheticVest(), entry: nil)
            try text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try "not an ecg".write(to: folder.appendingPathComponent("broken.csv"), atomically: true, encoding: .utf8)

        let result = try DatasetRun.run(folder: folder)

        #expect(result.rows.count == 3)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("dataset-results.csv").path))
        let broken = try #require(result.rows.first { $0.hasPrefix("broken.csv,") })
        #expect(broken.contains("false,unreadable"))
        let later = try #require(result.rows.first { $0.hasPrefix("P1_E02.csv,") })
        #expect(later.contains("P1_E01.csv"))
    }

    @Test func rowsNameTheBadLeadsTheLooseElectrodesAndTheLength() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = [
            ("P1_E01.csv", syntheticVest(seconds: 30)),
            ("P1_E02.csv", syntheticVest(seconds: 30, loose: [.la])),
            ("P2_E01.csv", syntheticVest(seconds: 12)),
        ]
        for (name, recording) in files {
            try ("# patient=\(name.prefix(2))\n" + ECGCSVWriter.csv(for: recording, entry: nil))
                .write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }

        let result = try DatasetRun.run(folder: folder)

        let written = try String(contentsOf: folder.appendingPathComponent("dataset-results.csv"), encoding: .utf8)
        #expect(written.hasPrefix(DatasetRun.header + "\n"))
        #expect(DatasetRun.header.hasSuffix(",status_vs_baseline,bad_leads,loose_electrodes,duration_s"))
        let fields = Dictionary(uniqueKeysWithValues: result.rows.map { row in
            let cells = row.components(separatedBy: ",")
            return (cells[0], Array(cells.suffix(3)))
        })
        #expect(fields["P1_E01.csv"] == ["", "", "30.0"])
        // LA off the skin spoils lead I (RA–LA) and III (LL–LA).
        #expect(fields["P1_E02.csv"] == ["I;III", "LA", "30.0"])
        #expect(fields["P2_E01.csv"] == ["", "", "12.0"], "Too short, though every lead is clean")
        #expect(result.summary.contains("Failed, shorter than 25 s: 1 of 1"))
        #expect(result.summary.contains("Failed, 25 s or longer: 1 of 2"))
        #expect(result.summary.contains("Most common bad leads, failures of 25 s or longer: I=1 III=1"))
        #expect(result.summary.contains("Later records not compared: later recording failed the check=1"))
    }
}

/// Runs a folder of converted dataset CSVs through the signal check and the rules.
/// Run with: TEST_RUNNER_DATASET_CSV_DIR=<folder> xcodebuild test ... -only-testing:ECGTests/DatasetRunTests
@Suite(.enabled(if: ProcessInfo.processInfo.environment["DATASET_CSV_DIR"] != nil))
struct DatasetRunTests {
    @Test func runsTheDataset() throws {
        let path = try #require(ProcessInfo.processInfo.environment["DATASET_CSV_DIR"])
        let result = try DatasetRun.run(folder: URL(fileURLWithPath: path))
        print(result.summary)
        #expect(!result.rows.isEmpty)
    }
}
