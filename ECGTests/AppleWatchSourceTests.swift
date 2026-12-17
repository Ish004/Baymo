import Foundation
import Testing
@testable import ECG

struct SimulatedWatchScenarioTests {
    @Test(arguments: [
        (DemoScenario.normal, nil as SignalLayer?),
        (.childMoving, .looksLikeECG),
        (.looseElectrode, .electrodes),
        (.movementDuringRecording, .electrodes),
        (.signalLostDuringRecording, .electrodes),
        (.abnormal, nil),
        (.unsure, nil),
    ])
    func scenarioFailsTheExpectedStep(scenario: DemoScenario, expected: SignalLayer?) throws {
        let recording = try #require(SimulatedWatchSource.recording(for: scenario, restingHeartRate: 104, endingAt: testStart))
        #expect(RecordingQualityCheck.evaluate(recording).failedLayer == expected)
    }

    @Test(arguments: [
        (DemoScenario.normal, RecordingStatus.noChange),
        (.abnormal, .abnormal),
        (.unsure, .unsure),
    ])
    func scenarioGivesTheExpectedResult(scenario: DemoScenario, expected: RecordingStatus) throws {
        let recording = try #require(SimulatedWatchSource.recording(for: scenario, restingHeartRate: 104, endingAt: testStart))
        let baseline = Baseline(recordedAt: testStart, heartRate: 104, source: "Test", device: .appleWatch)
        let quality = RecordingQualityCheck.evaluate(recording)
        #expect(RuleBasedAnalyzer().result(for: recording, quality: quality, baseline: baseline).status == expected)
    }

    @Test func noSignalHasNoRecording() {
        #expect(SimulatedWatchSource.recording(for: .noSignal, restingHeartRate: 104, endingAt: testStart) == nil)
    }
}

@MainActor
struct SourceModeTests {
    @Test func eachModeMakesItsSource() {
        let store = DemoStore()
        store.sourceModes[.appleWatch] = .simulated
        #expect(store.makeSource(for: .appleWatch) is SimulatedWatchSource)
        store.sourceModes[.appleWatch] = .real
        #expect(store.makeSource(for: .appleWatch) is HealthKitECGSource)
        store.sourceModes[.appleWatch] = .file
        #expect(store.makeSource(for: .appleWatch) is FileECGSource)
        store.sourceModes[.vest] = .simulated
        #expect(store.makeSource(for: .vest) is BluetoothVestSource)
    }

    @Test func legacyDemoPreferencesUseExternalBluetooth() throws {
        let old = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(AppPreferences()))
        #expect(old.resolvedVestLink == .bluetooth)
        let store = DemoStore(start: .firstVisit)
        store.preferences.vestLink = .onPhone
        store.preferences.demoResult = .usual
        #expect(store.preferences.resolvedVestLink == .bluetooth)
        #expect(store.makeSource(for: .vest) === store.bluetoothVest)
        let flow = RecordingFlow()
        flow.configure(with: .vest, store: store)
        #expect(flow.source === store.bluetoothVest)
        #expect(flow.demoResult == nil)
        #expect(flow.path.isEmpty)
        store.preferences.vestLink = .wifi
        #expect(store.makeSource(for: .vest) === store.externalVest)
        store.preferences.vestLink = nil
        store.preferences.externalSimulatorEnabled = true
        #expect(store.preferences.resolvedVestLink == .wifi)
    }

    @Test func simulatorsUseTheBaselineHeartRate() {
        let store = DemoStore()
        store.baseline.heartRate = 90
        #expect(store.simulationSettings.restingHeartRate == 90)
        store.reset(to: .firstVisit)
        #expect(store.simulationSettings.restingHeartRate == Double(DemoData.restingHeartRate))
    }

    @Test func theLaunchArgumentPicksTheSimulatedWatch() {
        #expect(DemoStore.makeForLaunch(arguments: ["-simulatedWatch"]).sourceModes[.appleWatch] == .simulated)
    }
}

struct SignalProblemTests {
    @Test func oneElectrodeIsNamedWithItsPlace() {
        let problem = SignalLayer.electrodes.problem(for: .vest, childName: "Rakha", electrodes: [.la])
        #expect(problem.reason == "Electrode 2, on the upper left side of the chest, isn't touching the skin.")
    }

    @Test func severalElectrodesAreListed() {
        let problem = SignalLayer.electrodes.problem(for: .vest, childName: "Rakha", electrodes: [.ra, .la, .rl, .ll])
        #expect(problem.reason.hasPrefix("Electrodes 1, 2, 4"))
        #expect(problem.reason.hasSuffix("aren't touching the skin."))
    }

    @Test func noElectrodeNamedSaysTheRecordingIsUnclear() {
        let problem = SignalLayer.electrodes.problem(for: .vest, childName: "Rakha", electrodes: [])
        #expect(problem.reason == "The recording isn't clear enough to read.")
    }

    @Test func aVestRecordingThatNeverArrivesIsWordedForTheRecording() {
        let problem = SignalLayer.received.problem(for: .vest, stage: .recording, childName: "Rakha", electrodes: [])
        #expect(problem.reason == "We haven't received the recording from the vest yet.")
        #expect(SignalLayer.received.title(for: .vest, stage: .recording) == "Recording received")
        #expect(SignalLayer.received.title(for: .vest) == "Vest connected")
    }
}
