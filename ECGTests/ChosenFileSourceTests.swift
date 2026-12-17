import Foundation
import Synchronization
import Testing
@testable import ECG

@MainActor
struct ChosenFileSourceTests {
    private func sampleURL(_ name: String = "sample-normal") throws -> URL {
        try #require(Bundle.main.url(forResource: name, withExtension: "csv"))
    }

    private func write(_ contents: Data, named name: String = "file.csv") throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try contents.write(to: url)
        return url
    }

    private func write(_ text: String) throws -> URL {
        try write(Data(text.utf8))
    }

    private func loaded(_ url: URL) async throws -> ECGRecording {
        let source = ChosenFileECGSource(file: url)
        try await source.prepare()
        return try #require(try await source.nextRecording(after: .now, timeout: .seconds(1)))
    }

    @Test func noFileFailsToPrepare() async {
        let source = ChosenFileECGSource()
        await #expect {
            try await source.prepare()
        } throws: { error in
            guard case ECGSourceError.noFileChosen = error else { return false }
            return true
        }
    }

    @Test func aSampleIsReadAsANewRecordingEachTime() async throws {
        let source = ChosenFileECGSource(file: try sampleURL())
        try await source.prepare()
        let first = try #require(try await source.nextRecording(after: .now, timeout: .seconds(1)))
        let second = try #require(try await source.nextRecording(after: .now, timeout: .seconds(1)))
        for recording in [first, second] {
            #expect(recording.device == .otherDevice)
            #expect(recording.storedLeads == [.i, .ii, .v1])
        }
        #expect(first.id != second.id)
        #expect(RecordingQualityCheck.evaluate(first).failedLayer == nil)
    }

    @Test func theFileIsReadOffTheMainThread() async throws {
        let source = ChosenFileECGSource(file: try sampleURL())
        let readOnMain = Mutex<Bool?>(nil)
        source.onRead = { readOnMain.withLock { $0 = Thread.isMainThread } }
        try await source.prepare()
        #expect(readOnMain.withLock { $0 } == false)
    }

    @Test func nothingBeforePrepare() async throws {
        let source = ChosenFileECGSource(file: try sampleURL())
        #expect(try await source.nextRecording(after: .now, timeout: .seconds(1)) == nil)
    }

    @Test func unreadableFilesFailToPrepare() async throws {
        let contents: [Data] = [
            Data(),
            Data([0xFF, 0xD8] + [UInt8](repeating: 0xFF, count: 1022)),
            Data("name,age\nIsh,4\n".utf8),
        ]
        for data in contents {
            let source = ChosenFileECGSource(file: try write(data))
            await #expect {
                try await source.prepare()
            } throws: { error in
                guard case ECGSourceError.unreadableFile = error else { return false }
                return true
            }
        }
    }

    @Test func aFiveMinuteFileLoads() async throws {
        let csv = ECGCSVWriter.csv(for: syntheticVest(seconds: 300), entry: nil)
        let recording = try await loaded(try write(csv))
        #expect(!recording.channels.isEmpty)
        for channel in recording.channels {
            #expect(channel.waveform.samples.count == 150_000)
        }
    }

    @Test func aSingleLeadFileIsChecked() async throws {
        let vest = syntheticVest(seconds: 30)
        let lead = try #require(vest.channels.first { $0.lead == .i })
        let rows = lead.waveform.samples.map { String(format: "%.4f", $0) }
        let csv = (["# sampleRate=500", "I"] + rows).joined(separator: "\n") + "\n"
        let recording = try await loaded(try write(csv))
        let report = RecordingQualityCheck.evaluate(recording)
        #expect(report.failedLayer == nil)
        #expect(report.bestLead == .i)
    }

    @Test func choosingAnotherFileReadsTheNewOne() async throws {
        let source = ChosenFileECGSource(file: try sampleURL("sample-loose"))
        try await source.prepare()
        let loose = try #require(try await source.nextRecording(after: .now, timeout: .seconds(1)))
        #expect(RecordingQualityCheck.evaluate(loose).failedLayer != nil)
        source.chosenFile = try sampleURL("sample-normal")
        #expect(try await source.nextRecording(after: .now, timeout: .seconds(1)) == nil)
        try await source.prepare()
        let normal = try #require(try await source.nextRecording(after: .now, timeout: .seconds(1)))
        #expect(RecordingQualityCheck.evaluate(normal).failedLayer == nil)
    }

    @Test func onlyTheFileSourceChoosesFiles() {
        #expect(ChosenFileECGSource().capabilities == SourceCapabilities(reportsStatus: false, controlsRecording: false, choosesFile: true))
        #expect(SimulatedVestSource(settings: { SimulationSettings() }).capabilities.choosesFile == false)
        #expect(FileECGSource(device: .appleWatch, file: nil).capabilities.choosesFile == false)
    }

    @Test func aPickedFileGoesStraightToTheCheck() throws {
        let url = try sampleURL()
        let flow = RecordingFlow()
        flow.start(with: .otherDevice, store: DemoStore(), guided: false, file: url)
        #expect(flow.path == [.check])
        let source = try #require(flow.source as? ChosenFileECGSource)
        #expect(source.chosenFile == url)
    }

    @Test func chooseFileReplacesTheFile() throws {
        let flow = RecordingFlow()
        flow.start(with: .otherDevice, store: DemoStore(), guided: false, file: try sampleURL())
        let other = try sampleURL("sample-loose")
        flow.chooseFile(other)
        #expect((flow.source as? ChosenFileECGSource)?.chosenFile == other)
    }

    @Test func otherDeviceAlwaysGetsAFreshFileSource() {
        let store = DemoStore()
        store.sourceModes[.otherDevice] = .simulated
        let first = store.makeSource(for: .otherDevice)
        #expect(first is ChosenFileECGSource)
        #expect(first !== store.makeSource(for: .otherDevice))
    }

    @Test func theLaunchArgumentPicksASample() {
        let store = DemoStore.makeForLaunch(arguments: ["-uiTesting", "-pickSample", "sample-loose"])
        #expect(store.sampleToPick == .looseElectrode)
    }

    @Test func aFileOverTheSizeLimitIsRefused() async throws {
        let url = try write("")
        let handle = try FileHandle(forWritingTo: url)
        try handle.seek(toOffset: UInt64(ChosenFileECGSource.maximumFileSize))
        try handle.write(contentsOf: Data([0x0A]))
        try handle.close()
        let source = ChosenFileECGSource(file: url)
        do {
            try await source.prepare()
            Issue.record("A file over the limit should not load")
        } catch ECGSourceError.unreadableFile(let reason) {
            #expect(reason == String(localized: "This file is too large to be one recording."))
        }
    }

    @Test func aFileAttemptLeavesTheScenarioForTheVest() {
        let store = DemoStore()
        store.scenario = .abnormal
        store.consumeScenario(for: SourceCapabilities(reportsStatus: false, controlsRecording: false, choosesFile: true))
        #expect(store.scenario == .abnormal)
        store.consumeScenario(for: SourceCapabilities(reportsStatus: true, controlsRecording: true))
        #expect(store.scenario == .normal)
    }
}
