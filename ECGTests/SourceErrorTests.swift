import Foundation
import Testing
@testable import ECG

struct SourceErrorTests {
    private let problem = SignalLayer.received.problem(for: .vest, stage: .recording, childName: "Mia", electrodes: [])

    @Test func aSourceErrorBecomesTheReasonAndKeepsTheFix() {
        let explained = problem.explaining(ECGSourceError.noFileChosen)
        #expect(explained.reason == ECGSourceError.noFileChosen.errorDescription)
        #expect(explained.fix == problem.fix)
    }

    @Test func noErrorKeepsTheProblem() {
        #expect(problem.explaining(nil).reason == problem.reason)
    }

    @Test func anErrorWithoutADescriptionKeepsTheProblem() {
        struct Plain: Error {}
        #expect(problem.explaining(Plain()).reason == problem.reason)
    }

    @Test func aFileSourceWithoutAFileFailsToPrepare() async {
        let source = FileECGSource(device: .vest, file: nil)
        await #expect(throws: ECGSourceError.self) { try await source.prepare() }
    }

    @Test func anUnknownUnitIsRejected() {
        #expect(throws: ECGFileError.unknownUnits("kV")) {
            try ECGCSVParser.parse("# sampleRate=500\n# units=kV\nII\n1\n", name: "t.csv", device: .vest)
        }
        #expect(ECGFileError.unknownUnits("kV").errorDescription?.contains("kV") == true)
    }

    @MainActor @Test func resetRestoresSourceModesAndFiles() throws {
        let store = DemoStore()
        try store.useSample(.normal, for: .vest)
        store.sourceModes[.appleWatch] = .file
        store.reset(to: .demo)
        #expect(store.loadedFiles.isEmpty)
        for device in RecordingDevice.allCases {
            #expect(store.sourceModes[device] == SourceMode.platformDefault(for: device))
        }
    }
}
