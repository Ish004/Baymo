import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import ECG

struct VestExportTests {
    @Test func readsPatient5CSVAsThreeLeadsAtOneThousandHertz() throws {
        let text = try sample("Patient5_CSV", "csv")
        let export = try #require(try VestExport.decode(text: text, name: "Patient5_CSV"))
        #expect(export.sampleRate == 1000)
        #expect(export.amplitudeCalibrated == false)
        #expect(export.channels.map(\.lead) == ["I", "II", "V1"])
        #expect(export.channels[0].samples.count == 9593)
        for channel in export.channels {
            let median = channel.samples.sorted()[channel.samples.count / 2]
            #expect(abs(median) < 0.001)
            let peak = channel.samples.map(abs).max() ?? 0
            #expect(peak > 0.4)
            #expect(peak < 5)
        }
        let recording = export.makeRecording(device: .otherDevice)
        #expect(recording.storedLeads == [.i, .ii, .v1])
        #expect(recording.deviceModel == "Vest raw CSV (uncalibrated amplitude)")
    }

    @Test func readsPatient5XMLRhythmAndDropsSilentLeads() throws {
        let text = try sample("Patient5_XML", "xml")
        let export = try #require(try VestExport.decode(text: text, name: "Patient5_XML"))
        #expect(export.sampleRate == 1000)
        #expect(export.amplitudeCalibrated == true)
        let leads = export.channels.map(\.lead)
        #expect(leads.contains("I"))
        #expect(leads.contains("II"))
        #expect(leads.contains("V1"))
        #expect(!leads.contains("V2"))
        let leadI = try #require(export.channels.first { $0.lead == "I" })
        #expect(leadI.samples.count == 10000)
        // First differences -4, -6, -4 at 4.88 µV, reconstructed then converted to mV.
        #expect(abs(leadI.samples[0] - Float(-4 * 4.88 / 1000)) < 0.0001)
        #expect(abs(leadI.samples[1] - Float(-10 * 4.88 / 1000)) < 0.0001)
        #expect(abs(leadI.samples[2] - Float(-14 * 4.88 / 1000)) < 0.0001)
    }

    @Test func leavesBaymoCSVToTheExistingParser() throws {
        let text = "# sampleRate=500\nI,II,V1\n0.1,0.2,0.3\n"
        #expect(try VestExport.decode(text: text, name: "baymo") == nil)
    }

    @Test func rawCSVHonoursAnExplicitRateAndUnit() throws {
        let text = "# sampleRate=500\n# units=uV\nLead_II_raw\n1000\n-500\n"
        let export = try #require(try VestExport.decode(text: text, name: "scaled"))
        #expect(export.sampleRate == 500)
        #expect(export.amplitudeCalibrated == true)
        #expect(export.channels[0].samples == [1, -0.5])
    }

    @Test func loadsRealStripsUsedByTheVestSimulator() throws {
        let strips = VestStrip.loadBundled()
        let names = Set(strips.map(\.name))
        let expected = [
            "Normal ECG",
            "Sinus arrhythmia",
            "Sinus bradycardia",
            "First-degree AV block",
            "Atrial fibrillation",
            "Atrial flutter",
            "Supraventricular tachycardia",
            "Ventricular premature complexes",
            "Ventricular tachycardia",
            "P00001 ventricular septal defect",
            "P01091 abnormal Q wave",
            "P01245 acute myocarditis",
        ]
        for name in expected {
            #expect(names.contains(name))
        }

        let normal = try #require(try VestExport.decode(text: sample("Normal ECG", "csv"), name: "Normal ECG"))
        #expect(normal.sampleRate == 500)
        #expect(normal.amplitudeCalibrated == true)
        #expect(normal.deviceModel.contains("P00011_E01"))
        let leadI = try #require(normal.channels.first { $0.lead == "I" })
        #expect(leadI.samples.count == 15000)
        #expect(abs(leadI.samples[0] - (-0.178895)) < 0.000001)
        let fixture = VestStrip(export: normal).bleFixture()
        #expect(fixture.id == "Normal ECG")
        #expect(fixture.frameCount == 7500)
    }

    private func sample(_ name: String, _ ext: String) throws -> String {
        let url = try #require(
            Bundle.main.url(forResource: name, withExtension: ext)
                ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Strips")
        )
        return try String(contentsOf: url, encoding: .utf8)
    }
}

struct VestBLETests {
    @Test func crcOf01020304MatchesLockedVector() {
        #expect(VestBLEPacket.crc16(Data([0x01, 0x02, 0x03, 0x04])) == 0x2BA1)
    }

    @Test func waveformRoundTripKeepsANegativeSample() throws {
        var samples = [Int16](repeating: 100, count: 12 * 5)
        samples[0] = -1234
        let encoded = VestBLEPacket.encodeWaveform(flags: VestBLE.Flag.noise, sequence: 42, leadOffMask: 0, samples: samples)
        #expect(encoded.count == 128)
        let decoded = try #require(VestBLEPacket.decodeWaveform(encoded))
        #expect(decoded.sequence == 42)
        #expect(decoded.samples[0] == -1234)
    }

    @Test func badCRCDoesNotDecodeButSequenceCanBePeeked() {
        let samples = [Int16](repeating: 10, count: 5)
        let data = VestBLEPacket.encodeWaveform(flags: 0, sequence: 3, leadOffMask: 0, samples: samples)
        var bytes = [UInt8](data)
        bytes[bytes.count - 2] ^= 0x01
        #expect(VestBLEPacket.decodeWaveform(Data(bytes)) == nil)
        #expect(VestBLEPacket.peekWaveformSequence(Data(bytes)) == 3)
    }

    @Test func statusRoundTripKeepsTheRevisedDuration() throws {
        let status = VestBLEPacket.Status(
            state: .streaming, scenarioId: 5, sessionId: 9, lastSequence: 3,
            leadOffMask: 0x01, flags: 0, durationSeconds: 45
        )
        let encoded = VestBLEPacket.encodeStatus(status)
        #expect(encoded.count == 18)
        #expect(try #require(VestBLEPacket.decodeStatus(encoded)) == status)
    }

    @Test func cursorReviseKeepsTheSessionAndRefusesAShorterElapsedLength() {
        var cursor = VestBLECursor(fixture: fixture(frames: 4))
        let start = ContinuousClock.now
        let started = cursor.start(durationSeconds: 30, now: start)
        #expect(started)
        let session = cursor.sessionId
        let later = start.advanced(by: .seconds(4))
        let lengthened = cursor.revise(durationSeconds: 10, now: later)
        #expect(lengthened)
        #expect(cursor.durationSeconds == 10)
        #expect(cursor.sessionId == session)
        let shortened = cursor.revise(durationSeconds: 3, now: later)
        #expect(!shortened)
        #expect(cursor.durationSeconds == 10)
    }

    @Test func cursorAcceptsAPlanDurationAndLoops() {
        var cursor = VestBLECursor(fixture: fixture(frames: 4))
        let started = cursor.start(durationSeconds: 45)
        #expect(started)
        var rejected = VestBLECursor(fixture: fixture(frames: 4))
        let rejectedStart = rejected.start(durationSeconds: 0)
        #expect(!rejectedStart)
        var sequences: [UInt16] = []
        for _ in 0 ..< 3 {
            let packet = cursor.nextWaveform(frameCount: 2, scenario: .clean)!
            sequences.append(VestBLEPacket.decodeWaveform(packet)!.sequence)
        }
        #expect(sequences == [0, 1, 2])
    }

    @Test func packetLossIsAGapAndABadCRCIsNotASample() {
        var cursor = VestBLECursor(fixture: fixture(frames: 4))
        let started = cursor.start(durationSeconds: 30)
        #expect(started)
        var assembler = VestBLEAssembler()
        for _ in 0 ..< 12 {
            if let packet = cursor.nextWaveform(frameCount: 1, scenario: .packetLoss) {
                assembler.ingestWaveform(packet)
            }
        }
        #expect(assembler.gaps == 1)
        #expect(assembler.crcErrors == 0)
        #expect(assembler.packetsOk == 11)
        #expect(assembler.frames.count == 11)
    }

    @Test func leadOffClearsTheMatchingElectrodesAndDoesNotInventTheSample() {
        let packet = VestBLEScenarioApplier.encodePacket(
            frames: [[10, 20, 30, 40, 50]],
            scenario: .leadOff(lead: .I),
            sequence: 0
        )!
        var assembler = VestBLEAssembler()
        let accepted = assembler.ingestWaveform(packet)
        #expect(accepted)
        let recording = VestBLECapture.recording(frames: assembler.frames, leadOffMask: assembler.lastLeadOffMask, flatline: false)
        #expect(recording.storedLeads == [.i, .ii, .iii, .aVR, .v1])
        #expect(recording.channel(.i)?.waveform.samples == [0])
        #expect(recording.channel(.ii)?.waveform.samples == [0.02])
        #expect(recording.electrodeContact?[.ra] == false)
        #expect(recording.electrodeContact?[.la] == false)
        #expect(recording.electrodeContact?[.v1] == true)
        #expect(recording.electrodeContact?[.rl] == true)
    }

    private func fixture(frames: Int) -> VestBLEFixture {
        var samples: [Int16] = []
        for frame in 0 ..< frames {
            for channel in 0 ..< 5 {
                samples.append(Int16(frame * 10 + channel))
            }
        }
        return VestBLEFixture(id: "synth", frameCount: frames, samples: samples)
    }
}

@MainActor
struct BluetoothCompletionTests {
    private func status(_ state: VestBLEStreamState) -> Data {
        VestBLEPacket.encodeStatus(.init(state: state, scenarioId: 0, sessionId: 42,
                                        lastSequence: 0, leadOffMask: 0, flags: 0))
    }

    private func addSamples(to source: BluetoothVestSource, packets: Int = 10) {
        for sequence in 0..<packets {
            source.receivePacket(VestBLEPacket.encodeWaveform(flags: 0, sequence: UInt16(sequence),
                leadOffMask: 0, samples: [Int16](repeating: 120, count: 12 * 5)), waveform: true)
        }
    }

    @Test(arguments: VestDemoOutcome.allCases)
    func simulatorOutcomeReachesResultAndSurvivesReload(outcome: VestDemoOutcome) async throws {
        let source = BluetoothVestSource()
        source.beginCapture(seconds: 3)
        let status = VestBLEPacket.Status(state: .streaming, scenarioId: 0, sessionId: 42,
            lastSequence: 0, leadOffMask: 0, flags: outcome.statusFlags | VestBLE.Flag.noise)
        source.receivePacket(VestBLEPacket.encodeStatus(status), waveform: false)
        #expect(source.captureDemoOutcome == outcome)
        addSamples(to: source)
        var stopped = status
        stopped.state = .stopped
        // A changed selection must never alter this recording's pinned outcome.
        stopped.flags = VestDemoOutcome.changed.statusFlags
        source.receivePacket(VestBLEPacket.encodeStatus(stopped), waveform: false)
        let signal = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(1)))
        let directory = URL.temporaryDirectory.appending(path: "BLE-Demo-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "ECG.store")
        let store = DemoStore(start: .firstVisit, database: try .onDisk(at: url))
        try store.enableSimulatorDemo()
        let baseline = try #require(store.activeBaselineID)
        let flow = RecordingFlow(); flow.source = source
        flow.finish(with: PendingResult(recording: signal,
            analysis: .init(status: .notAnalyzed, heartRate: 0, reasons: []), analyzerVersion: "capture-only"), store: store)
        let entry = try #require(store.recordings.first)
        let expected = DemoResultChoice(simulator: outcome)
        #expect(flow.path.last == .result)
        #expect(entry.status == expected.scriptedStatus)
        #expect(store.hasDemoResult(for: entry) == (outcome != .savedOnly))
        let reopened = DemoStore(start: nil, database: try .onDisk(at: url))
        #expect(reopened.allowsSimulatorDemo)
        #expect(reopened.activeBaselineID == baseline)
        #expect(reopened.recordings.first?.status == expected.scriptedStatus)
        #expect(reopened.recording(for: entry.id)?.channels == signal.channels)
        #expect(reopened.analyses(for: entry.id).first?.output?.comparison == expected.comparison)
        if outcome != .savedOnly {
            #expect(reopened.analyses(for: entry.id).first?.baselineID == baseline)
        }
        // A subsequent legacy session cannot inherit the prior scripted outcome.
        source.beginCapture(seconds: 3)
        source.receivePacket(VestBLEPacket.encodeStatus(stopped), waveform: false)
        #expect(source.captureDemoOutcome == nil)
        var legacy = status; legacy.sessionId = 43; legacy.flags = 0
        source.receivePacket(VestBLEPacket.encodeStatus(legacy), waveform: false)
        #expect(source.captureDemoOutcome == .savedOnly)
    }

    @Test func simulatorOverrideIsIgnoredWithoutExplicitDemoOptIn() async throws {
        let source = BluetoothVestSource()
        source.beginCapture(seconds: 3)
        source.receivePacket(VestBLEPacket.encodeStatus(.init(state: .streaming, scenarioId: 0,
            sessionId: 42, lastSequence: 0, leadOffMask: 0, flags: VestDemoOutcome.changed.statusFlags)), waveform: false)
        addSamples(to: source)
        source.receivePacket(status(.stopped), waveform: false)
        let signal = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(1)))
        for clinicLinked in [false, true] {
            let store = DemoStore(start: .firstVisit)
            store.preferences.clinicLinked = clinicLinked
            store.preferences.simulatorDemoEnabled = clinicLinked // A stale flag cannot affect a clinic profile.
            let flow = RecordingFlow(); flow.source = source
            flow.finish(with: PendingResult(recording: signal,
                analysis: .init(status: .notAnalyzed, heartRate: 0, reasons: []), analyzerVersion: "capture-only"), store: store)
            let entry = try #require(store.recordings.first)
            #expect(entry.status == .notAnalyzed)
            #expect(!store.hasDemoResult(for: entry))
            #expect(store.baselineVersions.isEmpty)
        }
    }

    @Test func lateStopCompletesShorterCaptureAndNavigatesToSavedResult() async throws {
        let source = BluetoothVestSource()
        source.beginCapture(seconds: 3)
        source.receivePacket(status(.streaming), waveform: false)
        addSamples(to: source)
        // Real BLE pacing can deliver fewer than duration * sampleRate frames.
        // A late status read must finish the accepted samples rather than wait for missing frames.
        let acknowledgement = Task {
            try await Task.sleep(for: .milliseconds(80))
            source.receivePacket(status(.stopped), waveform: false)
        }
        let recording = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(1)))
        try await acknowledgement.value
        #expect(recording.channels.allSatisfy { $0.waveform.samples.count == 120 })
        let store = DemoStore(start: .firstVisit)
        let flow = RecordingFlow()
        flow.source = source
        flow.finish(with: PendingResult(recording: recording,
            analysis: .init(status: .notAnalyzed, heartRate: 0, reasons: []), analyzerVersion: "capture-only"), store: store)
        #expect(flow.path.last == .result)
        #expect(store.recordings.first?.id == flow.savedEntryID)
        #expect(store.recordings.first?.status == .notAnalyzed)
    }

    @Test func queuedStopFromPreviousSessionDoesNotFailTheNewCapture() {
        let source = BluetoothVestSource()
        source.receivePacket(status(.stopped), waveform: false)
        source.beginCapture(seconds: 3)
        source.receivePacket(status(.stopped), waveform: false)
        #expect(source.sessionFailure == nil)
    }

    @Test func stopWithoutReadableSamplesFailsImmediately() async throws {
        let source = BluetoothVestSource()
        source.beginCapture(seconds: 3)
        source.receivePacket(status(.stopped), waveform: false)
        #expect(source.sessionFailure != nil)
        await #expect(throws: VestLinkError.self) {
            try await source.nextRecording(after: .distantPast, timeout: .seconds(1))
        }
    }

    @Test func missingStopAcknowledgementTimesOutWithoutInventingARecording() async throws {
        let source = BluetoothVestSource()
        source.beginCapture(seconds: 3)
        addSamples(to: source)
        await #expect(throws: VestLinkError.self) {
            try await source.nextRecording(after: .distantPast, timeout: .milliseconds(80))
        }
    }
}

@MainActor
struct PhysicalBeltTests {
    @Test func packetIsFifteenFramesOfThreeCounts() {
        var values: [Int32] = []
        for frame in 0 ..< 15 {
            for channel in 0 ..< 3 {
                values.append(Int32(frame * 10 + channel))
            }
        }
        values.append(contentsOf: [9, 9, 9, 9, 9])
        let frames = PhysicalBelt.decode(packet(values))
        #expect(frames?.count == 15)
        #expect(frames?.first == [0, 1, 2])
        #expect(frames?.last == [140, 141, 142])
        #expect(PhysicalBelt.decode(Data(repeating: 0, count: 10)) == nil)
        #expect(PhysicalBelt.batteryPercent(from: Data([56])) == 56)
        #expect(PhysicalBelt.batteryPercent(from: Data([1])) == 1)
        #expect(PhysicalBelt.batteryPercent(from: Data([100])) == 100)
        #expect(PhysicalBelt.batteryPercent(from: Data([0])) == nil)
        #expect(PhysicalBelt.batteryPercent(from: Data([101])) == nil)
        #expect(PhysicalBelt.batteryPercent(from: Data()) == nil)
    }

    @Test func debugFeedKeepsNotifiesBeforeARecording() {
        let source = BluetoothVestSource()
        source.recordsVestDebug = true
        var values = [Int32](repeating: 0, count: 50)
        values.replaceSubrange(42..<45, with: [11, 22, 33])
        source.receiveBeltPacket(packet(values))
        source.noteBeltBattery(Data([0]))
        #expect(source.batteryPercent == nil)
        #expect(source.vestDebug.packetCount == 1)
        #expect(source.vestDebug.decodedFrames == 15)
        #expect(source.vestDebug.lastPacketAccepted)
        #expect(source.vestDebug.lastCounts == [11, 22, 33])
        #expect(source.vestDebug.lastBatteryByte == 0)
        #expect(source.vestDebug.lines.contains { $0.kind == "Waveform" })
        #expect(source.vestDebug.lines.contains { $0.kind == "Battery" && $0.summary == "raw 0" })
    }

    @Test func aZeroBatteryReadingStaysHidden() {
        let source = BluetoothVestSource()
        source.beginBeltCapture(seconds: 1)
        source.noteBeltBattery(Data([0]))
        #expect(source.batteryPercent == nil)
        source.noteBeltBattery(Data([56]))
        #expect(source.batteryPercent == 56)
        source.noteBeltBattery(Data([20]))
        #expect(source.batteryPercent == 20)
    }

    @Test func recordingKeepsADCCountsAtTheReceivedRate() async throws {
        let source = BluetoothVestSource()
        let start = Date()
        source.beginBeltCapture(seconds: 1, at: start)
        source.receiveBeltPacket(packet(Array(repeating: 0, count: 4)), at: start.addingTimeInterval(0.1))
        source.receiveBeltPacket(packet(threeLeadPacket(base: 1_000_000)), at: start.addingTimeInterval(0.2))
        source.receiveBeltPacket(packet(threeLeadPacket(base: 2_000_000)), at: start.addingTimeInterval(0.6))
        source.receiveBeltPacket(packet(threeLeadPacket(base: 3_000_000)), at: start.addingTimeInterval(1.05))
        let recording = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(1)))
        #expect(recording.origin == .device)
        #expect(recording.deviceModel == "RCBE belt")
        #expect(recording.acquisition?.unit == "ADC counts")
        #expect(recording.electrodeContact == nil)
        #expect(recording.storedLeads == [.i, .ii, .v1])
        #expect(recording.channel(.i)?.waveform.samples.count == 30)
        #expect(recording.channel(.i)?.waveform.samples.first == 1_000_000)
        #expect(recording.channel(.ii)?.waveform.samples.first == 1_000_001)
        #expect(recording.channel(.v1)?.waveform.samples.first == 1_000_002)
        #expect(recording.channel(.i)?.waveform.sampleRate == 30)
        let reporter: any ECGStatusReporting = source
        #expect(reporter.reportsHeartbeat == false)
        #expect(reporter.reportsElectrodeContact == false)
    }

    @Test func aFullPacketClockIsEightHundredHertz() async throws {
        let source = BluetoothVestSource()
        let start = Date()
        source.beginBeltCapture(seconds: 3, at: start)
        let data = packet(threeLeadPacket(base: 1_000))
        for index in 0 ..< 160 {
            source.receiveBeltPacket(data, at: start.addingTimeInterval(Double(index) * 3 / 160))
        }
        source.receiveBeltPacket(data, at: start.addingTimeInterval(3.05))
        let recording = try #require(try await source.nextRecording(after: .distantPast, timeout: .seconds(1)))
        #expect(recording.storedLeads == [.i, .ii, .v1])
        #expect(recording.channel(.i)?.waveform.samples.count == 2_400)
        #expect(recording.channel(.ii)?.waveform.samples.count == 2_400)
        #expect(recording.channel(.v1)?.waveform.samples.count == 2_400)
        #expect(recording.channel(.i)?.waveform.sampleRate == 800)
        #expect(recording.channel(.i)?.waveform.samples.first == 1_000)
        #expect(recording.channel(.i)?.waveform.samples.dropFirst().first == 1_010)
        #expect(recording.channel(.v1)?.waveform.samples.first == 1_002)
        let csv = ECGCSVWriter.csv(for: recording, entry: nil)
        #expect(csv.contains("# units=ADC counts"))
        #expect(csv.contains("# sampleRate=800"))
        let parsed = try ECGCSVParser.parse(csv, name: "belt.csv", device: .vest)
        #expect(parsed.channel(.i)?.waveform.samples.first == 1_000)
    }

    @Test func aStoppedStreamDoesNotInventARecording() async throws {
        let source = BluetoothVestSource()
        let start = Date()
        source.beginBeltCapture(seconds: 2, at: start)
        source.receiveBeltPacket(packet(Array(repeating: 5, count: 50)), at: start.addingTimeInterval(0.2))
        source.receiveBeltPacket(packet(Array(repeating: 5, count: 50)), at: start.addingTimeInterval(2.05))
        await #expect(throws: VestLinkError.self) {
            try await source.nextRecording(after: .distantPast, timeout: .seconds(1))
        }
    }

    @Test func beltTimeoutNamesTheBelt() async {
        let source = BluetoothVestSource()
        source.beginBeltCapture(seconds: 30)
        do {
            _ = try await source.nextRecording(after: .distantPast, timeout: .milliseconds(80))
            Issue.record("The belt wait should time out")
        } catch let VestLinkError.timedOut(message) {
            #expect(message == "The belt did not finish the recording. Keep the app open and try again.")
        } catch {
            Issue.record("Unexpected error \(error)")
        }
    }

    @Test func millivoltTracesKeepThePaperScaleAndCountsFitTheRow() {
        let paper = RecordedECG(
            waveform: Waveform(samples: [0, 0, 1, 0, 0], sampleRate: 250),
            pointsPerMillivolt: 40
        ).path(in: CGRect(x: 0, y: 0, width: 100, height: 200))
        let paperBounds = paper.boundingRect
        #expect(abs(paperBounds.height - 40) < 0.5)

        let counts = (0 ..< 50).map { Float($0 * 100_000) }
        let fitted = RecordedECG(
            waveform: Waveform(samples: counts, sampleRate: 250),
            pointsPerMillivolt: 24
        ).path(in: CGRect(x: 0, y: 0, width: 200, height: 80))
        let fittedBounds = fitted.boundingRect
        #expect(fittedBounds.minY >= -1)
        #expect(fittedBounds.maxY <= 81)
        #expect(counts == (0 ..< 50).map { Float($0 * 100_000) })
    }

    @Test func paperChainMatchesSciPyOnAKnownTrace() {
        let counts = (0..<1600).map { index -> Float in
            let time = Double(index) / 800
            let millivolts = 100 + 1.2 * sin(2 * .pi * 5 * time) + 0.4 * sin(2 * .pi * 50 * time)
            return Float(millivolts / BeltMillivolts.millivoltsPerCount)
        }
        let recording = beltRecording(rate: 800, leads: [counts, counts, counts])
        let prepared = BeltMillivolts.forAnalysis(recording)
        let lead = prepared?.channel(.i)?.waveform.samples ?? []
        #expect(recording.acquisition?.unit == "ADC counts")
        #expect(prepared?.acquisition?.unit == "mV")
        #expect(prepared?.channel(.i)?.waveform.sampleRate == 800)
        let expected = [
            0: 0.063806088581, 100: -0.785001903186, 400: -0.008988672792,
            800: -0.023986856906, 1599: 0.156866255161,
        ]
        for (index, want) in expected {
            #expect(abs(Double(lead[index]) - want) < 0.0001)
        }
    }

    @Test func fullRecordingUsesTheFilteredTraceWhenTheCaptureCanBeScored() throws {
        let counts = (0..<1600).map { index -> Float in
            let time = Double(index) / 800
            let millivolts = 100 + 1.2 * sin(2 * .pi * 5 * time) + 0.4 * sin(2 * .pi * 50 * time)
            return Float(millivolts / BeltMillivolts.millivoltsPerCount)
        }
        let recording = beltRecording(rate: 800, leads: [counts, counts, counts])
        let displayed = try #require(BeltMillivolts.forDisplay(recording))
        let analyzed = try #require(BeltMillivolts.forAnalysis(recording))
        #expect(displayed.channel(.ii)?.waveform.samples == analyzed.channel(.ii)?.waveform.samples)
        #expect(displayed.channel(.ii)?.waveform.sampleRate == 800)
        #expect(displayed.acquisition?.unit == "mV")
        #expect(recording.acquisition?.unit == "ADC counts")
    }

    @Test func fullRecordingScalesCountsWhenTheCaptureCannotBeFiltered() throws {
        let counts = [Float](repeating: 4_400_000, count: 8)
        let recording = beltRecording(rate: 373.5, leads: [counts, counts, counts])
        #expect(BeltMillivolts.forAnalysis(recording) == nil)
        let displayed = try #require(BeltMillivolts.forDisplay(recording))
        let scaled = counts.map { Float(Double($0) * BeltMillivolts.millivoltsPerCount) }
        #expect(displayed.channel(.ii)?.waveform.samples == scaled)
        #expect(displayed.channel(.ii)?.waveform.sampleRate == 800)
        #expect(displayed.acquisition?.unit == "mV")
        #expect(recording.acquisition?.unit == "ADC counts")
    }

    @Test func aWideBeltCaptureIsFilteredForDisplayAndNotScored() throws {
        var leadII = [Float](repeating: 4_000_000, count: 80)
        leadII[40] = 6_000_000
        let quiet = [Float](repeating: 4_400_000, count: 80)
        let recording = beltRecording(rate: 800, leads: [quiet, leadII, quiet])
        #expect(BeltMillivolts.forAnalysis(recording) == nil)
        let displayed = try #require(BeltMillivolts.forDisplay(recording))
        #expect(displayed.channel(.i)?.waveform.sampleRate == 800)
        #expect(abs(displayed.channel(.i)?.waveform.samples[40] ?? 1) < 0.000_001)
        #expect(displayed.acquisition?.unit == "mV")
        #expect(recording.acquisition?.unit == "ADC counts")
    }

    @Test func aLossyBeltCaptureIsDrawnOnTheBeltClock() throws {
        let counts = [Float](repeating: 4_400_000, count: 80)
        let recording = beltRecording(rate: 373.5, leads: [counts, counts, counts])
        #expect(BeltMillivolts.forAnalysis(recording) == nil)
        let displayed = try #require(BeltMillivolts.forDisplay(recording))
        #expect(displayed.channel(.ii)?.waveform.sampleRate == 800)
        #expect(displayed.channel(.ii)?.waveform.samples.count == 80)
        #expect(abs(displayed.channel(.ii)?.waveform.samples[40] ?? 1) < 0.000_001)
        #expect(recording.channel(.ii)?.waveform.sampleRate == 373.5)
    }

    @Test func aColumnKeepsTheTallestSampleInIt() {
        let columns = PaperTrace.columns(samples: [0, 0, 1, 0, 0], sampleRate: 5, level: 0, from: 0, to: 1, count: 1)
        #expect(columns.count == 1)
        #expect(columns[0].high == 1)
        #expect(columns[0].low == 0)
    }

    @Test func vestDebugKeepsTheLastTenSeconds() {
        var live = VestDebugLive()
        live.appendBelt(frames: (0..<9_000).map { [Int32($0), Int32($0 + 1), Int32($0 + 2)] })
        #expect(live.kind == .belt)
        #expect(live.samples[.i]?.count == 8_000)
        #expect(live.samples[.i]?.first == 1_000)
        #expect(live.samples[.v1]?.last == 9_001)

        live.appendVestSim(frames: (0..<3_000).map { index in [Int16(index), Int16(index), 0, 0, Int16(index)] })
        #expect(live.kind == .vestSim)
        #expect(live.samples[.ii]?.count == 2_500)
        #expect(live.samples[.ii]?.first == 0.5)
        #expect(live.samples[.i]?.count == 2_500)
    }

    @Test func aDecodedBeltPacketFillsTheLiveWindow() {
        var feed = VestDebugFeed()
        feed.noteWaveform(Data([1, 2, 3]), frames: [[10, 20, 30], [11, 21, 31]], at: .now)
        #expect(feed.live.samples[.ii] == [20, 21])
        #expect(feed.lastCounts == [11, 21, 31])
    }

    @Test func vestDebugFiltersBeltCountsAndDrawsVestSimMillivolts() {
        var belt = VestDebugLive()
        belt.appendBelt(frames: (0..<80).map { _ in [Int32(4_400_000), Int32(4_400_000), Int32(4_400_000)] })
        let filtered = VestDebugPaper.leads(from: belt)
        #expect(filtered.map(\.name) == ["I", "II", "V1"])
        #expect(filtered[0].sampleRate == 800)
        #expect(abs(filtered[0].samples[40]) < 0.000_001)

        var simulator = VestDebugLive()
        simulator.appendVestSim(frames: (0..<20).map { _ in [Int16(1000), Int16(500), 0, 0, Int16(-250)] })
        let drawn = VestDebugPaper.leads(from: simulator)
        #expect(drawn.map(\.name) == ["I", "II", "V1"])
        #expect(drawn[0].sampleRate == 250)
        #expect(drawn[0].samples.allSatisfy { $0 == 1 })
        #expect(drawn[1].samples.allSatisfy { $0 == 0.5 })
        #expect(drawn[2].samples.allSatisfy { $0 == -0.25 })
    }

    @Test func aRecordingWithNoSamplesIsNotDrawn() {
        let recording = ECGRecording(
            device: .vest,
            deviceModel: "GE MAC 5",
            startDate: Date(timeIntervalSince1970: 0),
            channels: [ECGChannel(lead: .ii, waveform: Waveform(samples: [], sampleRate: 500))],
            origin: .imported
        )
        #expect(BeltMillivolts.forDisplay(recording) == nil)
    }

    @Test func aSavedMillivoltRecordingIsDrawnUnchanged() throws {
        let samples = [Float](repeating: 0.2, count: 20)
        let recording = ECGRecording(
            device: .vest,
            deviceModel: "GE MAC 5",
            startDate: Date(timeIntervalSince1970: 0),
            channels: [ECGChannel(lead: .ii, waveform: Waveform(samples: samples, sampleRate: 500))],
            origin: .imported
        )
        let displayed = try #require(BeltMillivolts.forDisplay(recording))
        #expect(displayed.channel(.ii)?.waveform.samples == samples)
        #expect(displayed.acquisition?.unit == nil)
    }

    @Test func oneMillivoltStaysTenMillimetresTall() {
        let pointsPerMillivolt = 10 * ScreenPaper.pointsPerMillimetre(pixelsPerPoint: 3)
        let row = CGRect(x: 0, y: 0, width: 400, height: 4 * pointsPerMillivolt)
        let pulse = RecordedECG(
            waveform: Waveform(samples: [0, 0, 1, 0, 0], sampleRate: 250),
            pointsPerMillivolt: pointsPerMillivolt,
            baselineFraction: 0.5,
            locksGain: true
        ).path(in: row)
        #expect(abs(pulse.boundingRect.height - pointsPerMillivolt) < 0.5)

        let spike = RecordedECG(
            waveform: Waveform(samples: [0, 50, 0], sampleRate: 250),
            pointsPerMillivolt: pointsPerMillivolt,
            baselineFraction: 0.5,
            locksGain: true
        ).path(in: row)
        #expect(abs(spike.boundingRect.height - 50 * pointsPerMillivolt) < 0.5)
    }

    @Test func aSlowBeltCaptureIsNotPrepared() {
        let counts = [Float](repeating: 4_400_000, count: 40)
        let recording = beltRecording(rate: 373.5, leads: [counts, counts, counts])
        #expect(BeltMillivolts.rateIsNearBeltClock(373.5) == false)
        #expect(BeltMillivolts.forAnalysis(recording) == nil)
    }

    @Test func aSaturatedLeadIsNotPrepared() {
        var leadII = [Float](repeating: 4_000_000, count: 40)
        leadII[20] = 6_000_000
        let quiet = [Float](repeating: 4_400_000, count: 40)
        let recording = beltRecording(rate: 800, leads: [quiet, leadII, quiet])
        #expect(BeltMillivolts.spanMillivolts(leadII) > BeltMillivolts.maximumSpanMillivolts)
        #expect(BeltMillivolts.spanMillivolts(quiet) < 1)
        #expect(BeltMillivolts.forAnalysis(recording) == nil)
    }

    @Test func aHospitalRecordingIsLeftInMillivolts() {
        let samples = [Float](repeating: 0.2, count: 20)
        let recording = ECGRecording(
            device: .vest,
            deviceModel: "GE MAC 5",
            startDate: Date(timeIntervalSince1970: 0),
            channels: [ECGChannel(lead: .ii, waveform: Waveform(samples: samples, sampleRate: 500))],
            origin: .imported
        )
        let prepared = BeltMillivolts.forAnalysis(recording)
        #expect(prepared?.channel(.ii)?.waveform.samples == samples)
        #expect(prepared?.acquisition?.unit == nil)
    }

    @Test func aCompleteBeltRecordingIsScoredFromMillivolts() async throws {
        let counts = (0..<8_000).map { index -> Float in
            let time = Double(index) / 800
            let millivolts = 200 + 0.8 * sin(2 * .pi * 2 * time)
            return Float(millivolts / BeltMillivolts.millivoltsPerCount)
        }
        let today = beltRecording(rate: 800, leads: [counts, counts, counts])
        let prepared = try #require(BeltMillivolts.forAnalysis(today))
        #expect(prepared.acquisition?.unit == "mV")
        #expect(abs(prepared.channel(.i)?.waveform.samples[100] ?? 0) < 5)
        let usual = millivoltRecording()
        let output = try await CoreMLSavedECGAnalyzer().analyze(ECGAnalysisInput(
            patientID: UUID(), recordingID: today.id, recording: today,
            baseline: PatientBaselineVersion(
                id: UUID(), patientID: UUID(), version: 1, createdAt: .now,
                title: "Check", sourceRecordingID: nil, sourceDescription: "Millivolt baseline",
                recording: usual)))
        #expect(output.comparison != .notAssessable)
    }

    @Test func aSlowBeltRecordingIsNotAssessed() async throws {
        let counts = [Float](repeating: 4_400_000, count: 8_000)
        let today = beltRecording(rate: 373.5, leads: [counts, counts, counts])
        let output = try await CoreMLSavedECGAnalyzer().analyze(ECGAnalysisInput(
            patientID: UUID(), recordingID: today.id, recording: today,
            baseline: PatientBaselineVersion(
                id: UUID(), patientID: UUID(), version: 1, createdAt: .now,
                title: "Check", sourceRecordingID: nil, sourceDescription: "Millivolt baseline",
                recording: millivoltRecording())))
        #expect(output.comparison == .notAssessable)
    }

    private func beltRecording(rate: Double, leads: [[Float]]) -> ECGRecording {
        ECGRecording(
            device: .vest,
            deviceModel: "RCBE belt",
            startDate: Date(timeIntervalSince1970: 0),
            channels: zip(PhysicalBelt.leads, leads).map { lead, samples in
                ECGChannel(lead: lead, waveform: Waveform(samples: samples, sampleRate: rate))
            },
            origin: .device,
            acquisition: ECGAcquisition(
                protocolVersion: 1, generatorVersion: "rcbe-belt-1", unit: "ADC counts",
                remoteStartedAt: Date(timeIntervalSince1970: 0),
                receivedAt: Date(timeIntervalSince1970: 0), telemetry: []
            )
        )
    }

    private func millivoltRecording() -> ECGRecording {
        let samples = (0..<2_500).map { index -> Float in
            Float(0.8 * sin(2 * .pi * Double(index) / 250))
        }
        return ECGRecording(
            device: .vest,
            deviceModel: "Simulator vest",
            startDate: Date(timeIntervalSince1970: 0),
            channels: [.i, .ii, .v1].map { lead in
                ECGChannel(lead: lead, waveform: Waveform(samples: samples, sampleRate: 250))
            },
            origin: .simulated
        )
    }

    private func threeLeadPacket(base: Int32) -> [Int32] {
        var values: [Int32] = []
        for frame in 0 ..< 15 {
            values.append(base + Int32(frame) * 10)
            values.append(base + Int32(frame) * 10 + 1)
            values.append(base + Int32(frame) * 10 + 2)
        }
        values.append(contentsOf: [0, 0, 0, 0, 0])
        return values
    }

    private func packet(_ values: [Int32]) -> Data {
        var data = Data()
        for value in values {
            var word = UInt32(bitPattern: value).littleEndian
            withUnsafeBytes(of: &word) { data.append(contentsOf: $0) }
        }
        return data
    }
}
