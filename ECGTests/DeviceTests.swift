import Foundation
import Testing
@testable import ECG

@MainActor
struct DeviceTests {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "ECGDeviceTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "ECG.store")
    }

    @Test func appleWatchIsHiddenByDefault() {
        #expect(RecordingDevice.offered(appleWatch: false) == [.vest, .otherDevice])
        #expect(DemoStore().offeredDevices == RecordingDevice.offered(appleWatch: RecordingDevice.appleWatchEnabled))
    }

    @Test func anotherDeviceNeverNeedsAGuide() {
        let store = DemoStore()
        #expect(store.completedRecordings[.otherDevice, default: 0] == 0)
        #expect(!store.needsGuide(for: .otherDevice))
        #expect(store.needsGuide(for: .vest) == (store.completedRecordings[.vest, default: 0] < DemoStore.guidedRecordings))
    }

    @Test func theLaunchArgumentOffersAppleWatch() {
        let with = DemoStore.makeForLaunch(arguments: ["-uiTesting", "-appleWatch"])
        #expect(with.offeredDevices == [.vest, .appleWatch, .otherDevice])
        let without = DemoStore.makeForLaunch(arguments: ["-uiTesting"])
        #expect(without.offeredDevices == RecordingDevice.offered(appleWatch: RecordingDevice.appleWatchEnabled))
    }

    @Test func aSavedAppleWatchPreferenceFallsBackToTheVest() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        do {
            let store = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
            store.preferredDevice = .appleWatch
        }
        let store = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(store.preferredDevice == .appleWatch)
        #expect(store.chosenDevice == .vest)
        store.offeredDevices = RecordingDevice.offered(appleWatch: true)
        #expect(store.chosenDevice == .appleWatch)
    }

    @Test func theVestIsSimulatedOnly() {
        #expect(SourceMode.available(for: .vest) == [.simulated])
        #expect(SourceMode.available(for: .otherDevice) == [.file])
        #expect(SourceMode.platformDefault(for: .otherDevice) == .file)
    }

    @Test func aShortRecordingIsTooShort() {
        let short = RecordingQualityCheck.evaluate(syntheticVest(seconds: 15))
        #expect(short.isTooShort)
        #expect(short.failedLayer == .electrodes)
        #expect(!RecordingQualityCheck.evaluate(syntheticVest(seconds: 30)).isTooShort)
    }

    @Test func fileProblemsNeverNameVestElectrodes() {
        let problem = SignalLayer.electrodes.problem(for: .otherDevice, stage: .recording, childName: "Ish", electrodes: [])
        #expect(problem.reason == "Part of the recording isn't clear enough to read.")
        #expect(!problem.fix.contains("Electrode"))
        let short = SignalLayer.electrodes.problem(for: .otherDevice, stage: .recording, childName: "Ish", electrodes: [], shortRecording: 15.4)
        #expect(short.reason == "This recording is only 15 seconds long.")
    }
}
