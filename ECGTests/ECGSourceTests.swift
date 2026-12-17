import Foundation
import Testing
@testable import ECG

struct SimulatedVestTimelineTests {
    private let allTouching = Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, true) })

    @Test func normalCheckConnectsHearsTheHeartAndReportsEveryElectrode() throws {
        let timeline = SimulatedVestSource.checkTimeline(for: .normal, looseElectrode: .la)
        #expect(timeline.count == 7)
        #expect(try #require(timeline.first).status.isConnected)
        let last = try #require(timeline.last).status
        #expect(last.heartbeatDetected == true)
        #expect(last.electrodeContact == allTouching)
    }

    @Test func noSignalNeverConnects() {
        #expect(SimulatedVestSource.checkTimeline(for: .noSignal, looseElectrode: .la).allSatisfy { !$0.status.isConnected })
    }

    @Test func childMovingHasNoHeartbeat() throws {
        let last = try #require(SimulatedVestSource.checkTimeline(for: .childMoving, looseElectrode: .la).last).status
        #expect(last.heartbeatDetected == false)
        #expect(last.electrodeContact == nil)
    }

    @Test func aLooseElectrodeIsReported() throws {
        let last = try #require(SimulatedVestSource.checkTimeline(for: .looseElectrode, looseElectrode: .v1).last).status
        #expect(last.electrodeContact?[.v1] == false)
        #expect(last.electrodeContact?.values.filter { $0 }.count == 4)
    }

    @Test func movementPausesForThreeSecondsAfterTheEvent() throws {
        let timeline = SimulatedVestSource.recordingTimeline(for: .movementDuringRecording, looseElectrode: .la)
        #expect(timeline.contains { $0.status.movementDetected && $0.fraction == 0.4 && $0.after == 0 })
        let last = try #require(timeline.last)
        #expect(!last.status.movementDetected)
        #expect(last.fraction == 0.4)
        #expect(last.after == 3)
        #expect(timeline.allSatisfy { $0.status.isRecording })
    }

    @Test func lostSignalStaysLostUntilTheParentRecordsAgain() throws {
        let timeline = SimulatedVestSource.recordingTimeline(for: .signalLostDuringRecording, looseElectrode: .la)
        let lost = try #require(timeline.first { $0.status.electrodeContact?[.la] == false })
        #expect(lost.fraction == 0.4)
        let last = try #require(timeline.last)
        #expect(last.status.electrodeContact?[.la] == false)
        #expect(timeline.allSatisfy { $0.status.isRecording })
    }

    @Test func aDisconnectedVestStaysDisconnectedUntilTheParentRecordsAgain() throws {
        let timeline = SimulatedVestSource.recordingTimeline(for: .vestDisconnectedDuringRecording, looseElectrode: .la)
        #expect(timeline.contains { !$0.status.isConnected && $0.fraction == 0.4 })
        let last = try #require(timeline.last)
        #expect(!last.status.isConnected)
        #expect(timeline.allSatisfy { $0.status.isRecording })
    }

    @Test func aNormalRecordingHasNoEvents() {
        #expect(SimulatedVestSource.recordingTimeline(for: .normal, looseElectrode: .la).count == 1)
    }
}

/// Every facilitator scenario through the simulated vest, the signal check and the rules.
struct SimulatedVestScenarioTests {
    private let baseline = Baseline(recordedAt: testStart, heartRate: 104, source: "Test", device: .vest, recording: syntheticVest(heartRate: 104))

    @Test(arguments: [
        (DemoScenario.normal, nil as SignalLayer?),
        (.childMoving, .looksLikeECG),
        (.looseElectrode, .electrodes),
        (.movementDuringRecording, nil),
        (.signalLostDuringRecording, nil),
        (.vestDisconnectedDuringRecording, nil),
        (.changeInPart, nil),
        (.abnormal, nil),
        (.unsure, nil),
    ])
    func scenarioFailsTheExpectedStep(scenario: DemoScenario, expected: SignalLayer?) throws {
        let recording = try #require(SimulatedVestSource.recording(for: scenario, looseElectrode: .la, restingHeartRate: 104, endingAt: testStart))
        #expect(RecordingQualityCheck.evaluate(recording).failedLayer == expected)
    }

    @Test(arguments: [
        (DemoScenario.normal, RecordingStatus.noChange),
        (.abnormal, .abnormal),
        (.unsure, .unsure),
        (.changeInPart, .abnormal),
    ])
    func scenarioGivesTheExpectedResult(scenario: DemoScenario, expected: RecordingStatus) throws {
        let recording = try #require(SimulatedVestSource.recording(for: scenario, looseElectrode: .la, restingHeartRate: 104, endingAt: testStart))
        let quality = RecordingQualityCheck.evaluate(recording)
        #expect(RuleBasedAnalyzer().result(for: recording, quality: quality, baseline: baseline).status == expected)
    }

    @Test func noSignalHasNoRecording() {
        #expect(SimulatedVestSource.recording(for: .noSignal, looseElectrode: .la, restingHeartRate: 104, endingAt: testStart) == nil)
    }

    @Test func theChosenLooseElectrodeIsFound() throws {
        let recording = try #require(SimulatedVestSource.recording(for: .looseElectrode, looseElectrode: .ll, restingHeartRate: 104, endingAt: testStart))
        #expect(RecordingQualityCheck.evaluate(recording).looseElectrodes == [.ll])
    }
}

@MainActor
struct ECGSourceTests {
    private func fast(_ scenario: DemoScenario = .normal) -> () -> SimulationSettings {
        { SimulationSettings(scenario: scenario, stepDelay: .milliseconds(1)) }
    }

    @Test func capabilitiesComeFromTheProtocols() {
        #expect(SimulatedVestSource(settings: fast()).capabilities == SourceCapabilities(reportsStatus: true, controlsRecording: true))
        #expect(FileECGSource(device: .vest, file: nil).capabilities == SourceCapabilities(reportsStatus: false, controlsRecording: false))
    }

    @Test func theVestStatusStreamPlaysTheCheck() async {
        let vest = SimulatedVestSource(settings: fast())
        var updates: [DeviceStatus] = []
        for await status in vest.statusUpdates() { updates.append(status) }
        #expect(updates.count == 7)
        #expect(updates.last?.electrodeContact?.count == 5)
    }

    @Test func afterStartingARecordingTheStreamPlaysTheRecordingOnce() async throws {
        let vest = SimulatedVestSource(settings: fast())
        try await vest.startRecording(duration: .milliseconds(50))
        // The recording stream stays open for problems injected live, so only its first status is read.
        var first: DeviceStatus?
        for await status in vest.statusUpdates() {
            first = status
            break
        }
        #expect(first?.isRecording == true)
        var next: [DeviceStatus] = []
        for await status in vest.statusUpdates() { next.append(status) }
        #expect(next.count == 7, "The next stream is the live check again")
    }

    @Test func vestRecordsTheRequestedDurationWithoutPadding() async throws {
        let vest = SimulatedVestSource(settings: fast())
        try await vest.startRecording(duration: .seconds(3))
        let recording = try #require(try await vest.nextRecording(after: .distantPast, timeout: .seconds(1)))
        #expect(recording.duration == 3)
        #expect(recording.storedLeads == [.i, .ii, .v1])
    }

    @Test func aFilePlaysBackAsANewRecording() async throws {
        let file = LoadedRecording(name: "test.csv", recording: syntheticWatch())
        let source = FileECGSource(device: .vest, file: file)
        try await source.prepare()
        let first = try #require(try await source.nextRecording(after: .now, timeout: .seconds(1)))
        let second = try #require(try await source.nextRecording(after: .now, timeout: .seconds(1)))
        #expect(first.device == .vest)
        #expect(first.id != second.id)
        #expect(first.channels == file.recording.channels)
    }

    @Test func noFileChosenFailsToPrepareAndDeliversNothing() async throws {
        let source = FileECGSource(device: .appleWatch, file: nil)
        await #expect(throws: ECGSourceError.self) { try await source.prepare() }
        #expect(try await source.nextRecording(after: .now, timeout: .seconds(1)) == nil)
    }
}

struct SampleRecordingTests {
    private let baseline = Baseline(recordedAt: testStart, heartRate: 104, source: "Test", device: .vest, recording: syntheticVest(heartRate: 104))

    private func checked(_ sample: SampleRecording) throws -> (QualityReport, AnalysisResult) {
        let recording = try sample.load(as: .vest).recording
        let quality = RecordingQualityCheck.evaluate(recording)
        return (quality, RuleBasedAnalyzer().result(for: recording, quality: quality, baseline: baseline))
    }

    @Test(arguments: SampleRecording.allCases)
    func everySampleLoads(sample: SampleRecording) throws {
        let loaded = try sample.load(as: .vest)
        #expect(loaded.name == "\(sample.rawValue).csv")
        #expect(loaded.recording.storedLeads == [.i, .ii, .v1])
        #expect(loaded.recording.channels.first?.waveform.sampleRate == 250)
        #expect(loaded.recording.duration == 30)
    }

    @Test func theNormalSampleIsNoChange() throws {
        let (quality, result) = try checked(.normal)
        #expect(quality.failedLayer == nil)
        #expect(result.status == .noChange)
    }

    @Test func theLooseSampleNamesElectrode2() throws {
        let (quality, _) = try checked(.looseElectrode)
        #expect(quality.failedLayer == .electrodes)
        #expect(quality.looseElectrodes == [.la])
        #expect(Electrode.la.number == 2)
    }

    @Test func theIrregularSampleIsAbnormal() throws {
        let (quality, result) = try checked(.irregular)
        #expect(quality.failedLayer == nil)
        #expect(result.status == .abnormal)
    }
}
