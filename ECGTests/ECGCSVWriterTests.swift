import Foundation
import Testing
@testable import ECG

@MainActor
struct ECGCSVWriterTests {
    private func entry(
        date: Date = testStart,
        notes: String = "",
        status: RecordingStatus = .unsure,
        symptoms: Set<Symptom> = [.tiresQuickly, .breathing]
    ) -> RecordingEntry {
        RecordingEntry(
            date: date, duration: 30, status: status, heartRate: 122, reasons: [],
            notes: notes, symptoms: symptoms, device: .vest, analyzerVersion: "Prototype rules 0.2"
        )
    }

    @Test func anExportReadsBackAsTheSameRecording() throws {
        var original = syntheticVest(seconds: 30)
        original.origin = .simulated
        let csv = ECGCSVWriter.csv(for: original, entry: entry())
        let parsed = try ECGCSVParser.parse(csv, name: "x.csv", device: .vest)
        #expect(parsed.storedLeads == [.i, .ii, .v1])
        #expect(parsed.channels.first?.waveform.sampleRate == 500)
        #expect(parsed.deviceModel == "Test vest")
        #expect(parsed.origin == .simulated)
        #expect(abs(parsed.startDate.timeIntervalSince(original.startDate)) < 1)
        for (a, b) in zip(original.channels, parsed.channels) {
            #expect(a.waveform.samples.count == b.waveform.samples.count)
            for (x, y) in zip(a.waveform.samples, b.waveform.samples) {
                #expect(abs(x - y) <= 0.00005 + 1e-6)
            }
        }
    }

    @Test func commentLinesCarryTheOutcome() {
        let csv = ECGCSVWriter.csv(for: syntheticVest(seconds: 2), entry: entry())
        let lines = csv.components(separatedBy: "\n")
        #expect(lines.contains("# status=unsure"))
        #expect(lines.contains("# heartRate=122"))
        #expect(lines.contains("# analyzer=Prototype rules 0.2"))
        #expect(lines.contains("# signs=breathing;tiresQuickly"))
        #expect(lines.contains { $0.range(of: #"^# start=\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$"#, options: .regularExpression) != nil })
    }

    @Test func unanalysedExportDoesNotClaimAHeartRate() {
        let captured = entry(status: .notAnalyzed)
        let csv = ECGCSVWriter.csv(for: syntheticVest(seconds: 2), entry: captured)
        #expect(csv.contains("# status=notAnalyzed"))
        #expect(!csv.contains("# heartRate="))
        let index = ECGCSVWriter.index([.init(entry: captured, recording: nil, file: "capture.csv")])
        #expect(index.contains(",notAnalyzed,,"))
    }

    @Test func unevenLeadsExportTheCommonLength() {
        let recording = ECGRecording(
            device: .vest, deviceModel: nil, startDate: testStart,
            channels: [
                ECGChannel(lead: .i, waveform: Waveform(samples: Array(repeating: 0.1, count: 1000), sampleRate: 500)),
                ECGChannel(lead: .v1, waveform: Waveform(samples: Array(repeating: 0.2, count: 600), sampleRate: 500)),
            ]
        )
        let csv = ECGCSVWriter.csv(for: recording, entry: nil)
        let rows = csv.components(separatedBy: "\n").filter { !$0.isEmpty && !$0.hasPrefix("#") }
        #expect(rows.count == 601)
        #expect(rows.first == "I,V1")
    }

    @Test func notesAreQuotedAsOneCell() {
        let quoted = entry(notes: #"He said "ouch", then slept"#)
        let multiline = entry(notes: "line one\nline two")
        let index = ECGCSVWriter.index([
            ECGCSVWriter.IndexRow(entry: quoted, recording: nil, file: ""),
            ECGCSVWriter.IndexRow(entry: multiline, recording: syntheticVest(seconds: 2), file: "b.csv"),
        ])
        #expect(index.contains(#""He said ""ouch"", then slept""#))
        #expect(index.contains("\"line one\nline two\""))
        #expect(index.components(separatedBy: "\n").first == "file,start,device,device_model,duration_s,status,heart_rate,analyzer,signs,note")
    }

    @Test func fileNamesAreSortableAndUnique() {
        let date = ISO8601DateFormatter().date(from: "2026-10-21T08:03:00Z")!
        let name = ECGCSVWriter.fileName(for: entry(date: date))
        #expect(name.range(of: #"^2026-10-21_0803_[0-9a-f]{6}\.csv$"#, options: .regularExpression) != nil)
    }

    @Test func theIndexStartIsTheRecordingStart() {
        let recording = syntheticVest(seconds: 2)
        let withSignal = entry(date: testStart.addingTimeInterval(600))
        let withoutSignal = entry(date: testStart.addingTimeInterval(7_200))
        let lines = ECGCSVWriter.index([
            ECGCSVWriter.IndexRow(entry: withSignal, recording: recording, file: "a.csv"),
            ECGCSVWriter.IndexRow(entry: withoutSignal, recording: nil, file: ""),
        ]).components(separatedBy: "\n")
        let fileStart = ECGCSVWriter.csv(for: recording, entry: withSignal).components(separatedBy: "\n")
            .first { $0.hasPrefix("# start=") }?.dropFirst("# start=".count)
        #expect(fileStart == "1970-01-12T13:46:40Z")
        #expect(lines[1].hasPrefix("a.csv,\(fileStart ?? ""),"), "Matches the file's # start=")
        // No signal: the entry's date (when it finished) less its 30 s.
        #expect(lines[2].hasPrefix(",1970-01-12T15:46:10Z,"))
    }

    @Test func exportAllWritesTheIndexAndOneFilePerRecording() async throws {
        let store = DemoStore()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = try ExportWork.writeFolder(store.recordings, container: store.modelContainer, to: folder)
        #expect(urls.count == store.recordings.count + 1)
        #expect(urls.contains { $0.lastPathComponent == "recordings.csv" })
        let index = try String(contentsOf: folder.appendingPathComponent("recordings.csv"), encoding: .utf8)
        #expect(index.components(separatedBy: "\n").filter { !$0.isEmpty }.count == store.recordings.count + 1)

        let zip = try await RecordingExporter.exportAll(store: store)
        defer { try? FileManager.default.removeItem(at: zip) }
        #expect(zip.pathExtension == "zip")
        let size = try FileManager.default.attributesOfItem(atPath: zip.path)[.size] as? Int ?? 0
        #expect(size > 0)
        let unzipped = zip.deletingLastPathComponent().appendingPathComponent("ECG recordings")
        #expect(!FileManager.default.fileExists(atPath: unzipped.path), "Only the zip is left behind")
    }

    @Test func exportAllReadsSignalsFromTheSavedData() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ECGExportTests-\(UUID())", isDirectory: true)
            .appendingPathComponent("ECG.store")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let recorded = entry()
        let vest = syntheticVest(seconds: 30)
        do {
            let store = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
            store.save(recorded, recording: vest)
        }
        // A fresh launch: nothing is cached, so every signal comes from the database, read off the main actor.
        let store = DemoStore(start: nil, database: try .onDisk(at: url))
        let entries = store.recordings
        let container = store.modelContainer
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = try await Task.detached {
            try ExportWork.writeFolder(entries, container: container, to: folder)
        }.value

        #expect(urls.map(\.lastPathComponent) == ["recordings.csv", ECGCSVWriter.fileName(for: recorded)])
        let text = try String(contentsOf: urls[1], encoding: .utf8)
        #expect(text == ECGCSVWriter.csv(for: vest, entry: recorded))
    }
}
