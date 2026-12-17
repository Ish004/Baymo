import Foundation
import Testing
@testable import ECG

@MainActor
struct RecordingFlowTests {
    @Test func scriptedDemoOutcomesRemainSeparateFromImportedSignals() throws {
        for choice in DemoResultChoice.allCases {
            let store = DemoStore(start: .firstVisit)
            store.usesTestVestFixture = true
            store.preferences.demoResult = choice
            let flow = RecordingFlow()
            flow.start(with: .vest, store: store, guided: false)
            var signal = try #require(SimulatedVestSource.recording(for: choice.signalScenario, looseElectrode: .ra, restingHeartRate: 80, endingAt: .now))
            signal.origin = .simulated
            let result = PendingResult(recording: signal, analysis: AnalysisResult(status: .notAnalyzed, heartRate: 0, reasons: []), analyzerVersion: "capture-only")
            flow.finish(with: result, store: store)
            let entry = try #require(store.recordings.first)
            #expect(entry.status == choice.scriptedStatus)
            #expect(store.hasDemoResult(for: entry) == (choice.comparison != nil))
            if let comparison = choice.comparison { #expect(store.analyses(for: entry.id).first?.output?.comparison == comparison) }
            #expect(store.activeBaselineID == nil)
            let importedFlow = RecordingFlow()
            importedFlow.start(with: .otherDevice, store: store, guided: false)
            signal.origin = .imported
            importedFlow.finish(with: PendingResult(recording: signal, analysis: AnalysisResult(status: .notAnalyzed, heartRate: 0, reasons: []), analyzerVersion: "capture-only"), store: store)
            let imported = try #require(store.recordings.first)
            #expect(imported.status == .notAnalyzed)
            #expect(!store.hasDemoResult(for: imported))
        }
    }

    @Test func stepsFollowWhatTheSourceCanDo() {
        let vest = SourceCapabilities(reportsStatus: true, controlsRecording: true)
        let statusOnly = SourceCapabilities(reportsStatus: true, controlsRecording: false)
        let controlOnly = SourceCapabilities(reportsStatus: false, controlsRecording: true)
        let finishedRecordings = SourceCapabilities(reportsStatus: false, controlsRecording: false)

        // A source that reports and controls runs the whole session on one screen.
        #expect(RecordingFlow.step(after: .guide, capabilities: vest) == .session)
        #expect(RecordingFlow.step(after: .guide, capabilities: statusOnly) == .liveCheck)
        #expect(RecordingFlow.step(after: .liveCheck, capabilities: statusOnly) == .check)
        #expect(RecordingFlow.step(after: .guide, capabilities: controlOnly) == .record)
        #expect(RecordingFlow.step(after: .guide, capabilities: finishedRecordings) == .check)
    }

    @Test func oneWayOutPerScreen() {
        #expect(FlowToolbar.showsClose(leading: .cancel, hidesBackButton: false, isRoot: true))
        #expect(!FlowToolbar.showsClose(leading: .cancel, hidesBackButton: false, isRoot: false))
        #expect(FlowToolbar.showsClose(leading: .cancel, hidesBackButton: true, isRoot: false))
        #expect(!FlowToolbar.showsClose(leading: .none, hidesBackButton: true, isRoot: true))
        #expect(!FlowToolbar.showsClose(leading: .stopRecording, hidesBackButton: true, isRoot: false))
    }

    @Test func everySymptomHasAShortTitle() {
        for symptom in Symptom.allCases {
            #expect(!symptom.shortTitle.isEmpty)
            // Never longer. Some, such as "Fever", are the same.
            #expect(symptom.shortTitle.count <= symptom.title.count)
        }
    }

    @Test func theExternalVestStartsWithTheSession() {
        let flow = RecordingFlow()
        flow.start(with: .vest, store: DemoStore(), guided: false)
        #expect(flow.path == [.session])
        #expect(flow.device == .vest)
        #expect(flow.source is BluetoothVestSource)
    }

    @Test func homeStartSkipsGetReadyForTheVestAfterItsGuidedRecordings() {
        // The demo has done its guided vest recordings.
        let store = DemoStore()
        #expect(!store.needsGuide(for: .vest))
        #expect(store.startsAtSession)
    }

    @Test func homeStartOpensGetReadyWhileTheVestIsStillGuided() {
        let store = DemoStore(start: .firstVisit)
        store.analyzer = RuleBasedAnalyzer()
        #expect(store.needsGuide(for: .vest))
        #expect(!store.startsAtSession)
    }

    @Test func homeStartOpensGetReadyForAFileOrAnotherDevice() {
        let vestFile = DemoStore()
        vestFile.usesTestVestFixture = true
        vestFile.sourceModes[.vest] = .file
        #expect(!vestFile.startsAtSession)

        let otherDevice = DemoStore()
        otherDevice.preferredDevice = .otherDevice
        #expect(!otherDevice.startsAtSession)
    }

    @Test func startingNowOpensTheSession() {
        let flow = RecordingFlow()
        flow.startNow(store: DemoStore())
        #expect(flow.path == [.session])
    }

    @Test func aVestFileGoesStraightToTheCheck() {
        let store = DemoStore()
        store.usesTestVestFixture = true
        store.sourceModes[.vest] = .file
        let flow = RecordingFlow()
        flow.start(with: .vest, store: store, guided: false)
        #expect(flow.path == [.check])
    }

    @Test func aGuidedStartOpensTheGuide() {
        let flow = RecordingFlow()
        flow.start(with: .appleWatch, store: DemoStore(), guided: true)
        #expect(flow.path == [.guide])
        #expect(flow.device == .appleWatch)
    }
}

struct LiveCheckTests {
    private let all = SignalLayer.allCases
    private let touching = Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, true) })

    @Test func waitsForTheFirstStatus() {
        #expect(LiveCheck.states(status: nil, finished: false, layers: all) == [.received: .checking, .looksLikeECG: .waiting, .electrodes: .waiting])
    }

    @Test func aVestThatNeverConnectsFailsWhenTimeIsUp() {
        #expect(LiveCheck.states(status: nil, finished: true, layers: all)[.received] == .failed)
        #expect(LiveCheck.states(status: DeviceStatus(isConnected: false), finished: true, layers: all)[.received] == .failed)
        #expect(LiveCheck.states(status: DeviceStatus(isConnected: false), finished: false, layers: all)[.received] == .checking)
    }

    @Test func electrodesStillReportingAreBeingChecked() {
        let status = DeviceStatus(isConnected: true, electrodeContact: [.ra: true, .la: true], heartbeatDetected: true)
        #expect(LiveCheck.states(status: status, finished: false, layers: all)[.electrodes] == .checking)
        #expect(LiveCheck.states(status: status, finished: true, layers: all)[.electrodes] == .failed)
    }

    @Test func aLooseElectrodeFailsAtOnce() {
        var contact = touching
        contact[.v1] = false
        let status = DeviceStatus(isConnected: true, electrodeContact: contact, heartbeatDetected: true)
        #expect(LiveCheck.states(status: status, finished: false, layers: all)[.electrodes] == .failed)
    }

    @Test func allGreenPasses() {
        let status = DeviceStatus(isConnected: true, electrodeContact: touching, heartbeatDetected: true)
        #expect(LiveCheck.states(status: status, finished: false, layers: all).values.allSatisfy { $0 == .passed })
    }

    @Test func noHeartbeatFailsTheSecondRow() {
        let status = DeviceStatus(isConnected: true, heartbeatDetected: false)
        let states = LiveCheck.states(status: status, finished: false, layers: all)
        #expect(states[.looksLikeECG] == .failed)
        #expect(states[.electrodes] == .waiting)
    }

    @Test func withoutAHeartbeatRowTheElectrodesFollowTheConnection() {
        let status = DeviceStatus(isConnected: true, electrodeContact: touching)
        let states = LiveCheck.states(status: status, finished: false, layers: [.received, .electrodes])
        #expect(states == [.received: .passed, .electrodes: .passed])
    }

    @Test func aConnectedBeltWithoutAContactMapPasses() {
        let status = DeviceStatus(isConnected: true)
        let layers = LiveCheck.layers(reportsHeartbeat: false, reportsElectrodeContact: false)
        #expect(layers == [.received])
        #expect(LiveCheck.states(status: status, finished: false, layers: layers) == [.received: .passed])
    }

    @Test func aMissingContactMapStillFailsWhenTheElectrodeRowIsIncluded() {
        let status = DeviceStatus(isConnected: true)
        let layers = LiveCheck.layers(reportsHeartbeat: false, reportsElectrodeContact: true)
        #expect(LiveCheck.states(status: status, finished: false, layers: layers)[.electrodes] == .checking)
        #expect(LiveCheck.states(status: status, finished: true, layers: layers)[.electrodes] == .failed)
    }
}

@MainActor
struct DemoDataTests {
    @Test func theDemoBaselineHasAVestRecording() {
        let baseline = DemoData.baseline
        #expect(baseline.recording?.storedLeads == [.i, .ii, .v1])
        #expect(baseline.heartRate == DemoData.restingHeartRate)
    }

    @Test func theDemoHistoryIsAnalysedByTheRules() throws {
        let history = DemoData.history()
        #expect(Set(history.map(\.entry.status)) == [.noChange, .unsure, .abnormal])
        #expect(history.allSatisfy { $0.recording != nil && $0.entry.analyzerVersion == RuleBasedAnalyzer().version })
        let yesterdayMorning = try #require(history.first {
            Calendar.current.isDateInYesterday($0.entry.date) && Calendar.current.component(.hour, from: $0.entry.date) < 12
        })
        #expect(yesterdayMorning.entry.status == .unsure)
        #expect(yesterdayMorning.entry.reasons.contains { $0.contains("vs baseline 104 bpm") })
        #expect(yesterdayMorning.entry.notedSymptoms == [.tiresQuickly])
    }

    /// Monday 26 October 2026: the 14 days since the last visit are 12 to 25 October.
    @Test func theDemoHistoryFillsTheDaysSinceTheVisitWithAMissedCheckAndAnExtraRecording() {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: 9))!
        let history = DemoData.history(now: now, calendar: calendar).map(\.entry)
        #expect(history.map(\.date) == history.map(\.date).sorted(by: >), "Newest first")
        #expect(Set(history.map { calendar.component(.day, from: $0.date) }) == Set(12...25))

        // Judged by the demo plan, which starts 14 days before today.
        let store = DemoStore()
        let days = (1...14).map { store.planDay(calendar.date(byAdding: .day, value: -$0, to: .now)!) }
        #expect(days.allSatisfy { $0.expected == 2 })
        #expect(days.flatMap(\.checks).filter { $0.state == .missed }.count == 1)
        #expect(days.flatMap(\.checks).filter { if case .done = $0.state { true } else { false } }.count == 27)
        // The extra recording, and the one made from a note, which is an extra too because that day has its two checks.
        #expect(days.flatMap(\.extras).count == 2)
    }
}

@MainActor
struct LoadedFileTests {
    @Test func aSampleBecomesTheVestSource() throws {
        let store = DemoStore()
        store.usesTestVestFixture = true
        try store.useSample(.looseElectrode, for: .vest)
        #expect(store.sourceModes[.vest] == .file)
        #expect(store.loadedFiles[.vest]?.name == "sample-loose.csv")
        #expect(store.makeSource(for: .vest) is FileECGSource)
    }

    @Test func aFileFromFilesIsRead() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "watch-test.csv")
        try "# sampleRate=500\nI\n0.1\n0.2\n".write(to: url, atomically: true, encoding: .utf8)
        let store = DemoStore()
        try store.useFile(at: url, for: .appleWatch)
        #expect(store.sourceModes[.appleWatch] == .file)
        #expect(store.loadedFiles[.appleWatch]?.recording.device == .appleWatch)
    }
}
