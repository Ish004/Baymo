# One ECG Data Interface — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every ECG (Apple Watch, the simulated vest, CSV files, future devices) reaches the app as one `ECGRecording` through one `ECGSource` protocol, and goes through one signal check and one analyzer.

**Architecture:**
- **New pure types.** These live in `ECG/Signal/` and are `nonisolated`:
  - `ECGRecording`, the CSV parser, `RecordingQualityCheck`, `RuleBasedAnalyzer`;
  - the static timelines of the simulators.
- **Sources.** These are main-actor classes behind `ECGSource`, plus two optional capabilities: `ECGStatusReporting` and `ECGRecordingControl`. The recording flow picks its screens from those capabilities, not from the device.
- **Order of work.** The pure layers are built first, alongside the old code. Then Apple Watch switches over, then the vest. Then the facilitator panel gets file import.

**Tech Stack:** Swift 5 language mode, SwiftUI, Observation, HealthKit (read-only), Swift Testing, XCUITest. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-10-19-ecg-data-interface-design.md`

## Global Constraints

- **Toolchain:** Xcode 27.1, iOS 27 deployment target, `SWIFT_VERSION = 5.0`, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, approachable concurrency on.
  - Pure signal and model types are declared `nonisolated` (as `BeatDetector` and `Waveform` already are).
- **Dependencies:** none from third parties.
- **Project file:** don't edit `project.pbxproj`. `ECG/`, `ECGTests/` and `ECGUITests/` are file-system-synchronized groups: new files, including the CSVs in `ECG/Samples/`, are picked up automatically.
- **Commits:** author and committer are `danilmvv` (the repo-local git config already sets this). No `Co-Authored-By` or any other trailer.
- **Copy:**
  - UI strings use `String(localized:)` or `LocalizedStringKey`, in English.
  - No clinical wording or threshold is presented as approved. Every analysis number lives in `AnalysisThresholds`, marked as a placeholder for RSAB and the team.
- **Parent screens:** they never show a waveform or the model's reasons.
- **Accessibility identifiers:** the existing ones stay unchanged, with one exception: `watch.continue` becomes `check.continue`, because the check screen is shared by every device.
- **Running tests.** Run them on the iPhone 18 Pro simulator:
  ```bash
  SIM=61136236-B8AE-4F1D-A23B-26CFF94A05B8
  pgrep -x xcodebuild && echo "Another xcodebuild is running: wait for it to finish"
  xcrun simctl bootstatus $SIM -b > /dev/null
  xcodebuild test -project ECG.xcodeproj -scheme ECG \
    -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath build/DerivedData \
    -only-testing:ECGTests/<SuiteName> 2>&1 | grep -E "error:|passed|failed|TEST (SUCCEEDED|FAILED)" | tail -40
  ```
  - Use `-only-testing:ECGTests` for all unit tests and `-only-testing:ECGUITests` for all UI tests. `build/` is git-ignored.
  - **Quirk:** if xcodebuild sits at "Waiting for simulator", or a previous run was killed, do this before running again:
    1. Kill xcodebuild.
    2. Run `xcrun simctl shutdown $SIM`.
    3. Wait until `xcrun simctl list devices | grep $SIM` shows `Shutdown`.
    4. Boot it with `xcrun simctl bootstatus $SIM -b`.
  - macOS has no `timeout` command.

## Review Focus

These are the inputs most likely to bite a real user that the spec doesn't mention. Each line has a test in the owning task.

1. **CSV saved by Excel or on Windows** (CRLF line endings, a byte-order mark, a trailing delimiter): it still parses. Covered in Task 3.
2. **The baseline and today's recording share no lead** (for example a watch baseline with only lead I and a CSV with only V1): the rhythm and shape rules are skipped, with no crash and no false alarm. Covered in Task 5.
3. **Two electrodes loose at once:** every limb electrode is named, in vest number order, and the wording handles a list. Covered in Tasks 4 and 7.
4. **A status-reporting vest that never connects or never finishes reporting:** the live check fails when its timeout runs out instead of spinning forever. Covered in Task 8.
5. **"From file" chosen without a file:** the source fails to prepare and the check fails at "Recording received" instead of waiting. Covered in Task 6.

---

### Task 1: Recording model

**Files:**
- Create: `ECG/Signal/ECGRecording.swift`
- Modify: `ECG/Model/Models.swift` (the `RecordingDevice`, `Waveform` and `Electrode` declarations)
- Test: `ECGTests/ECGRecordingTests.swift`

**Interfaces:**
- **Produces:**
  - `ECGLead` (`.i .ii .iii .aVR .aVL .aVF .v1…v6`, `limbLeads`, `preference`)
  - `ECGChannel(lead:waveform:)`
  - `DeviceRhythm` (same cases as today's `WatchClassification`, plus `doctorDescription`)
  - `DeviceInterpretation(rhythm:heartRate:)`
  - `ECGRecording(id:device:deviceModel:startDate:channels:deviceInterpretation:electrodeContact:)`, with:
    - `duration`, `endDate`, `storedLeads`, `availableLeads`, `primaryChannel: ECGChannel?`, `channel(_:) -> ECGChannel?`
    - `id` is a `var`, defaulting to `UUID()`
  - `Waveform.combined(with:_:)`
  - `Waveform`, `RecordingDevice` and `Electrode` become `Codable`.

- [ ] **Step 1: Write the failing test**

Create `ECGTests/ECGRecordingTests.swift`:

```swift
import Foundation
import Testing
@testable import ECG

struct ECGRecordingTests {
    private func recording(_ channels: [(ECGLead, [Float])]) -> ECGRecording {
        ECGRecording(
            device: .vest,
            startDate: Date(timeIntervalSince1970: 0),
            channels: channels.map { ECGChannel(lead: $0.0, waveform: Waveform(samples: $0.1, sampleRate: 500)) }
        )
    }

    @Test func derivesTheOtherLimbLeadsFromIAndII() throws {
        let r = recording([(.i, [1, 2]), (.ii, [3, 6])])
        #expect(try #require(r.channel(.iii)).waveform.samples == [2, 4])
        #expect(try #require(r.channel(.aVR)).waveform.samples == [-2, -4])
        #expect(try #require(r.channel(.aVL)).waveform.samples == [-0.5, -1])
        #expect(try #require(r.channel(.aVF)).waveform.samples == [2.5, 5])
        #expect(r.availableLeads == [.i, .ii, .iii, .aVR, .aVL, .aVF])
    }

    @Test func derivesLeadIFromIIAndIII() throws {
        let r = recording([(.ii, [3, 6]), (.iii, [2, 4])])
        #expect(try #require(r.channel(.i)).waveform.samples == [1, 2])
    }

    @Test func aSingleLeadHasNothingToDerive() {
        let r = recording([(.i, [1, 2])])
        #expect(r.channel(.iii) == nil)
        #expect(r.availableLeads == [.i])
    }

    @Test func primaryChannelPrefersIIThenI() {
        #expect(recording([(.v1, [0]), (.i, [0]), (.ii, [0])]).primaryChannel?.lead == .ii)
        #expect(recording([(.v1, [0]), (.i, [0])]).primaryChannel?.lead == .i)
        #expect(recording([(.v5, [0])]).primaryChannel?.lead == .v5)
        #expect(recording([]).primaryChannel == nil)
    }

    @Test func durationIsTheLongestChannel() {
        let r = ECGRecording(device: .vest, startDate: Date(timeIntervalSince1970: 0), channels: [
            ECGChannel(lead: .i, waveform: Waveform(samples: Array(repeating: 0, count: 1000), sampleRate: 500)),
            ECGChannel(lead: .v1, waveform: Waveform(samples: Array(repeating: 0, count: 500), sampleRate: 500)),
        ])
        #expect(r.duration == 2)
        #expect(r.endDate == Date(timeIntervalSince1970: 2))
    }

    @Test func survivesEncodingAndDecoding() throws {
        var r = recording([(.i, [0.1, 0.2]), (.v1, [-0.3, 0.4])])
        r.deviceModel = "RCBE vest v1"
        r.deviceInterpretation = DeviceInterpretation(rhythm: .sinusRhythm, heartRate: 98)
        r.electrodeContact = [.ra: true, .la: false]
        let data = try JSONEncoder().encode(r)
        #expect(try JSONDecoder().decode(ECGRecording.self, from: data) == r)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run the test command with `-only-testing:ECGTests/ECGRecordingTests`.
Expected: the build fails with `cannot find 'ECGRecording' in scope`.

- [ ] **Step 3: Make the shared types Codable**

In `ECG/Model/Models.swift` replace:
- `nonisolated enum RecordingDevice: String, CaseIterable, Identifiable {` with `nonisolated enum RecordingDevice: String, CaseIterable, Identifiable, Codable, Sendable {`
- `nonisolated struct Waveform: Sendable {` with `nonisolated struct Waveform: Codable, Equatable, Sendable {`
- `nonisolated enum Electrode: String, CaseIterable, Identifiable {` with `nonisolated enum Electrode: String, CaseIterable, Identifiable, Codable, Sendable {`

- [ ] **Step 4: Write the model**

Create `ECG/Signal/ECGRecording.swift`:

```swift
import Foundation

/// Standard ECG lead names. Adapters map a device's channels onto these.
nonisolated enum ECGLead: String, Codable, CaseIterable, Identifiable, Sendable {
    case i = "I"
    case ii = "II"
    case iii = "III"
    case aVR
    case aVL
    case aVF
    case v1 = "V1"
    case v2 = "V2"
    case v3 = "V3"
    case v4 = "V4"
    case v5 = "V5"
    case v6 = "V6"

    var id: Self { self }

    /// Judged first when looking for a loose electrode.
    static let limbLeads: Set<ECGLead> = [.i, .ii, .iii]

    /// Preferred order for the heart rate, the doctor's first strip and the baseline comparison.
    static let preference: [ECGLead] = [.ii, .i, .v1, .iii, .aVF, .aVL, .aVR, .v2, .v3, .v4, .v5, .v6]
}

/// One channel of a recording: a lead and its trace.
nonisolated struct ECGChannel: Codable, Equatable, Sendable {
    var lead: ECGLead
    var waveform: Waveform
}

/// The device's own rhythm reading, when it gives one. Apple Watch does; the vest probably doesn't.
nonisolated enum DeviceRhythm: String, Codable, Sendable {
    case sinusRhythm
    case atrialFibrillation
    case inconclusiveLowHeartRate
    case inconclusiveHighHeartRate
    case inconclusivePoorReading
    case inconclusiveOther
    case notSet

    var doctorDescription: String {
        switch self {
        case .sinusRhythm: String(localized: "Sinus rhythm")
        case .atrialFibrillation: String(localized: "Atrial fibrillation")
        case .inconclusiveLowHeartRate: String(localized: "Inconclusive, low heart rate")
        case .inconclusiveHighHeartRate: String(localized: "Inconclusive, high heart rate")
        case .inconclusivePoorReading: String(localized: "Poor recording")
        case .inconclusiveOther: String(localized: "Inconclusive")
        case .notSet: String(localized: "Not classified")
        }
    }
}

/// What the device concluded itself.
nonisolated struct DeviceInterpretation: Codable, Equatable, Sendable {
    var rhythm: DeviceRhythm
    /// Beats per minute, as the device measured it.
    var heartRate: Double?
}

/// One ECG from any device or file. Everything after the adapter works with this alone.
nonisolated struct ECGRecording: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    /// What the child wore.
    var device: RecordingDevice
    /// For example "Apple Watch Series 10", "RCBE vest v1" or a file name.
    var deviceModel: String?
    var startDate: Date
    /// Only the channels the device gave. Other limb leads are derived on demand.
    var channels: [ECGChannel]
    var deviceInterpretation: DeviceInterpretation?
    /// Contact per electrode, when the device reports it.
    var electrodeContact: [Electrode: Bool]?

    var duration: TimeInterval {
        channels.map(\.waveform.duration).max() ?? 0
    }

    var endDate: Date { startDate.addingTimeInterval(duration) }

    var storedLeads: [ECGLead] { channels.map(\.lead) }

    /// The stored leads plus the limb leads that can be derived, in standard order.
    var availableLeads: [ECGLead] {
        let stored = Set(storedLeads)
        let canDerive = stored.intersection(ECGLead.limbLeads).count >= 2
        return ECGLead.allCases.filter { lead in
            switch lead {
            case .i, .ii, .iii, .aVR, .aVL, .aVF: stored.contains(lead) || canDerive
            default: stored.contains(lead)
            }
        }
    }

    /// The best channel for the heart rate and for the doctor's first strip.
    var primaryChannel: ECGChannel? {
        for lead in ECGLead.preference {
            if let channel = storedChannel(lead) { return channel }
        }
        return channels.first
    }

    /// A stored channel, or a limb lead derived from two others (Einthoven and Goldberger).
    func channel(_ lead: ECGLead) -> ECGChannel? {
        if let stored = storedChannel(lead) { return stored }
        guard let i = limbLead(.i), let ii = limbLead(.ii) else { return nil }
        let derived: Waveform? = switch lead {
        case .i: i
        case .ii: ii
        case .iii: i.combined(with: ii) { i, ii in ii - i }
        case .aVR: i.combined(with: ii) { i, ii in -(i + ii) / 2 }
        case .aVL: i.combined(with: ii) { i, ii in i - ii / 2 }
        case .aVF: i.combined(with: ii) { i, ii in ii - i / 2 }
        default: nil
        }
        return derived.map { ECGChannel(lead: lead, waveform: $0) }
    }

    private func storedChannel(_ lead: ECGLead) -> ECGChannel? {
        channels.first { $0.lead == lead }
    }

    /// Lead I or II, stored or derived from the other two limb leads.
    private func limbLead(_ lead: ECGLead) -> Waveform? {
        if let stored = storedChannel(lead) { return stored.waveform }
        switch lead {
        case .i:
            guard let ii = storedChannel(.ii)?.waveform, let iii = storedChannel(.iii)?.waveform else { return nil }
            return ii.combined(with: iii) { ii, iii in ii - iii }
        case .ii:
            guard let i = storedChannel(.i)?.waveform, let iii = storedChannel(.iii)?.waveform else { return nil }
            return i.combined(with: iii) { i, iii in i + iii }
        default:
            return nil
        }
    }
}

nonisolated extension Waveform {
    /// Combines two traces sample by sample. Uses the shorter length and this trace's sample rate.
    func combined(with other: Waveform, _ combine: (Float, Float) -> Float) -> Waveform {
        let count = min(samples.count, other.samples.count)
        var result: [Float] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            result.append(combine(samples[index], other.samples[index]))
        }
        return Waveform(samples: result, sampleRate: sampleRate)
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run with `-only-testing:ECGTests/ECGRecordingTests`. Expected: 6 tests pass, `TEST SUCCEEDED`.

- [ ] **Step 6: Commit**

```bash
git add ECG/Signal/ECGRecording.swift ECG/Model/Models.swift ECGTests/ECGRecordingTests.swift
git commit -m "Add one ECG recording model for every device"
```

---

### Task 2: Faster synthetic signal, simulated vest leads, average beats

**Files:**
- Modify: `ECG/Signal/SyntheticECGSignal.swift` (whole file below)
- Modify: `ECG/Signal/BeatDetector.swift`
- Test: `ECGTests/SignalToolsTests.swift`

**Interfaces:**
- **Consumes:** `ECGLead`, `ECGChannel` (Task 1).
- **Produces:**
  - `SyntheticECGSignal.beatVoltage(at:)`
  - `SyntheticECGSignal.vestChannels(heartRate:seconds:sampleRate:irregular:noise:looseElectrodes:seed:) -> [ECGChannel]`, returning leads I, II, V1
  - `SyntheticECGSignal.vestLeadScales`, `SyntheticECGSignal.looseElectrodeNoise`
  - `BeatAnalysis.rPeaks: [Int]`, `BeatAnalysis.averageBeat: [Double]?`
  - `BeatShape.resampled(_:to:)`, `BeatShape.similarity(_:_:)`

- [ ] **Step 1: Write the failing test**

Create `ECGTests/SignalToolsTests.swift`:

```swift
import Foundation
import Testing
@testable import ECG

struct SignalToolsTests {
    private func looksLikeAHeartbeat(_ channel: ECGChannel) -> Bool {
        let beats = BeatDetector.analyze(channel.waveform.samples, sampleRate: channel.waveform.sampleRate)
        return beats.beatCount >= 10 && (beats.shapeConsistency ?? 0) >= 0.5
    }

    @Test func samplesFollowTheBeatFormula() {
        let beats = SyntheticECGSignal.beatTimes(heartRate: 90, until: 4, irregular: false)
        let samples = SyntheticECGSignal.samples(heartRate: 90, seconds: 3, sampleRate: 250)
        for index in stride(from: 0, to: samples.count, by: 7) {
            let t = Double(index) / 250
            let expected = SyntheticECGSignal.voltage(at: t, beats: beats) + 0.05 * sin(2 * .pi * 0.25 * t)
            #expect(abs(Double(samples[index]) - expected) < 1e-5)
        }
    }

    @Test func fiveMinutesAreQuickToGenerate() {
        let elapsed = ContinuousClock().measure {
            _ = SyntheticECGSignal.samples(heartRate: 100, seconds: 300, sampleRate: 500)
        }
        #expect(elapsed < .seconds(3))
    }

    @Test func cleanVestLeadsAllShowTheHeartbeat() throws {
        let channels = SyntheticECGSignal.vestChannels(heartRate: 100, seconds: 30)
        #expect(channels.map(\.lead) == [.i, .ii, .v1])
        for channel in channels {
            #expect(looksLikeAHeartbeat(channel))
            let rate = try #require(BeatDetector.analyze(channel.waveform.samples, sampleRate: 500).heartRate)
            #expect(abs(rate - 100) < 4)
        }
    }

    @Test(arguments: [
        (Electrode.ra, Set<ECGLead>([.i, .ii])),
        (.la, [.i, .iii]),
        (.ll, [.ii, .iii]),
        (.v1, [.v1]),
        (.rl, [.i, .ii, .iii, .v1]),
    ])
    func aLooseElectrodeSpoilsOnlyItsLeads(loose: Electrode, spoiled: Set<ECGLead>) throws {
        let recording = ECGRecording(
            device: .vest,
            startDate: .now,
            channels: SyntheticECGSignal.vestChannels(heartRate: 100, seconds: 30, looseElectrodes: [loose])
        )
        for lead in [ECGLead.i, .ii, .iii, .v1] {
            let channel = try #require(recording.channel(lead))
            #expect(looksLikeAHeartbeat(channel) == !spoiled.contains(lead), "lead \(lead.rawValue)")
        }
    }

    @Test func averageBeatSpansTheBeatWindow() throws {
        let samples = SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500, noise: 0.01)
        let analysis = BeatDetector.analyze(samples, sampleRate: 500)
        #expect(analysis.rPeaks.count == analysis.beatCount)
        // 0.1 s before the R peak to 0.15 s after, at 500 Hz.
        #expect(try #require(analysis.averageBeat).count == 126)
    }

    @Test func resamplingKeepsTheShape() {
        #expect(BeatShape.resampled([0, 1, 2], to: 5) == [0, 0.5, 1, 1.5, 2])
        let fast = BeatDetector.analyze(SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500), sampleRate: 500)
        let slow = BeatDetector.analyze(SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 250), sampleRate: 250)
        #expect(BeatShape.similarity(fast.averageBeat ?? [], slow.averageBeat ?? []) > 0.99)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run with `-only-testing:ECGTests/SignalToolsTests`. Expected: the build fails because `vestChannels`, `rPeaks`, `averageBeat` and `BeatShape` don't exist.

- [ ] **Step 3: Rewrite `ECG/Signal/SyntheticECGSignal.swift`**

```swift
import Foundation

/// Generates an ECG-shaped signal from a formula. Used for the simulated vest and Apple Watch,
/// demo data and tests. Not real data.
nonisolated enum SyntheticECGSignal {
    // Gaussian P, Q, R, S and T waves relative to the R peak: (offset in s, height in mV, width in s).
    private static let waves: [(offset: Double, height: Double, width: Double)] = [
        (-0.16, 0.12, 0.022),
        (-0.03, -0.12, 0.009),
        (0, 1, 0.011),
        (0.03, -0.25, 0.01),
        (0.24, 0.28, 0.04),
    ]

    /// How strongly each simulated vest lead sees the heartbeat. V1 faces away from the heart's main axis.
    static let vestLeadScales: [(lead: ECGLead, scale: Double)] = [(.i, 0.6), (.ii, 1.0), (.v1, -0.5)]

    /// Noise from an electrode that isn't touching the skin, in millivolts.
    static let looseElectrodeNoise = 0.6

    /// R-peak times in seconds. `irregular` spreads the intervals like an irregular rhythm.
    static func beatTimes(heartRate: Double, until end: Double, irregular: Bool) -> [Double] {
        let interval = 60 / heartRate
        var times: [Double] = []
        var t = 0.35
        var beat = 0.0
        while t < end {
            times.append(t)
            let jitter = irregular ? 0.35 * sin(beat * 2.7 + 1.3) : 0.03 * sin(beat * 1.9)
            t += interval * (1 + jitter)
            beat += 1
        }
        return times
    }

    /// One beat's voltage `dt` seconds from its R peak.
    static func beatVoltage(at dt: Double) -> Double {
        var value = 0.0
        for wave in waves {
            let d = dt - wave.offset
            value += wave.height * exp(-(d * d) / (2 * wave.width * wave.width))
        }
        return value
    }

    static func voltage(at t: Double, beats: [Double]) -> Double {
        var value = 0.0
        for beat in beats where abs(t - beat) < 0.5 {
            value += beatVoltage(at: t - beat)
        }
        return value
    }

    /// Samples in millivolts. `noise` adds uniform noise of that amplitude; `heartbeat: false` gives noise only.
    static func samples(
        heartRate: Double,
        seconds: Double,
        sampleRate: Double,
        irregular: Bool = false,
        noise: Double = 0,
        heartbeat: Bool = true,
        seed: UInt64 = 1
    ) -> [Float] {
        var generator = SeededGenerator(seed: seed)
        let beats = heartbeat ? beatTimes(heartRate: heartRate, until: seconds + 1, irregular: irregular) : []
        let count = Int(seconds * sampleRate)
        var result: [Float] = []
        result.reserveCapacity(count)
        // Beats are in time order, so only the few within half a second of `t` are visited.
        var firstBeat = 0
        for index in 0..<count {
            let t = Double(index) / sampleRate
            while firstBeat < beats.count, beats[firstBeat] <= t - 0.5 {
                firstBeat += 1
            }
            var voltage = 0.0
            var beat = firstBeat
            while beat < beats.count, beats[beat] < t + 0.5 {
                voltage += beatVoltage(at: t - beats[beat])
                beat += 1
            }
            let wander = 0.05 * sin(2 * .pi * 0.25 * t)
            let jitter = noise > 0 ? Double.random(in: -noise...noise, using: &generator) : 0
            result.append(Float(voltage + wander + jitter))
        }
        return result
    }

    /// Simulated vest leads I, II and V1 from one heartbeat. A loose electrode adds noise to the leads
    /// that use it, as in a real recording: RA to I and II, LA to I, LL to II, V1 to V1, and RL (the
    /// reference) to everything. So derived lead III = II − I stays clean when only RA is loose.
    static func vestChannels(
        heartRate: Double,
        seconds: Double,
        sampleRate: Double = 500,
        irregular: Bool = false,
        noise: Double = 0.01,
        looseElectrodes: Set<Electrode> = [],
        seed: UInt64 = 1
    ) -> [ECGChannel] {
        let heart = samples(heartRate: heartRate, seconds: seconds, sampleRate: sampleRate, irregular: irregular)
        let count = heart.count
        var generator = SeededGenerator(seed: seed &+ 100)
        func noiseTrace(_ amplitude: Double) -> [Double] {
            var trace = [Double](repeating: 0, count: count)
            guard amplitude > 0 else { return trace }
            for index in 0..<count {
                trace[index] = Double.random(in: -amplitude...amplitude, using: &generator)
            }
            return trace
        }
        func electrodeNoise(_ electrode: Electrode) -> [Double] {
            noiseTrace(looseElectrodes.contains(electrode) ? looseElectrodeNoise : 0)
        }
        let ra = electrodeNoise(.ra)
        let la = electrodeNoise(.la)
        let ll = electrodeNoise(.ll)
        let v1 = electrodeNoise(.v1)
        let fromElectrodes: [ECGLead: [Double]] = [
            .i: zip(la, ra).map { $0 - $1 },
            .ii: zip(ll, ra).map { $0 - $1 },
            .v1: v1,
        ]
        return vestLeadScales.map { entry in
            let own = noiseTrace(noise)
            let reference = electrodeNoise(.rl)
            let extra = fromElectrodes[entry.lead] ?? [Double](repeating: 0, count: count)
            var samples: [Float] = []
            samples.reserveCapacity(count)
            for index in 0..<count {
                samples.append(Float(entry.scale * Double(heart[index]) + own[index] + extra[index] + reference[index]))
            }
            return ECGChannel(lead: entry.lead, waveform: Waveform(samples: samples, sampleRate: sampleRate))
        }
    }
}

/// SplitMix64, so generated signals are the same on every run.
nonisolated struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
```

- [ ] **Step 4: Add peaks, average beat and `BeatShape` to `ECG/Signal/BeatDetector.swift`**

Replace the `BeatAnalysis` struct with:

```swift
nonisolated struct BeatAnalysis: Sendable {
    let beatCount: Int
    /// Beats per minute from the median beat-to-beat interval.
    let heartRate: Double?
    /// Coefficient of variation of beat-to-beat intervals. Higher means a less regular rhythm.
    let rhythmVariability: Double?
    /// Mean correlation of each beat with the average beat (0–1). Real heartbeats look alike; noise doesn't.
    let shapeConsistency: Double?
    /// Sample index of each R peak.
    var rPeaks: [Int] = []
    /// The average beat from 0.1 s before to 0.15 s after the R peak, in mV. Nil with fewer than 3 whole beats.
    var averageBeat: [Double]?

    static let empty = BeatAnalysis(beatCount: 0, heartRate: nil, rhythmVariability: nil, shapeConsistency: nil)
}
```

In `BeatDetector.analyze`, replace everything from `guard intervals.count >= 2 else {` to the end of the function with:

```swift
        guard intervals.count >= 2 else {
            return BeatAnalysis(beatCount: rPeaks.count, heartRate: nil, rhythmVariability: nil, shapeConsistency: nil, rPeaks: rPeaks)
        }
        let median = intervals.sorted()[intervals.count / 2]
        let mean = intervals.reduce(0, +) / Double(intervals.count)
        let variance = intervals.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(intervals.count)
        let shape = beatShape(samples: samples, rPeaks: rPeaks, sampleRate: sampleRate)

        return BeatAnalysis(
            beatCount: rPeaks.count,
            heartRate: 60 / median,
            rhythmVariability: sqrt(variance) / mean,
            shapeConsistency: shape?.consistency,
            rPeaks: rPeaks,
            averageBeat: shape?.average
        )
    }
```

Replace the whole `private static func shapeConsistency(samples:rPeaks:sampleRate:) -> Double?` with:

```swift
    /// The average beat, and how closely each beat matches it.
    private static func beatShape(samples: [Float], rPeaks: [Int], sampleRate: Double) -> (average: [Double], consistency: Double)? {
        let before = Int(sampleRate * 0.1)
        let after = Int(sampleRate * 0.15)
        let beats: [[Double]] = rPeaks.compactMap { peak in
            guard peak - before >= 0, peak + after < samples.count else { return nil }
            return samples[(peak - before)...(peak + after)].map(Double.init)
        }
        guard beats.count >= 3 else { return nil }
        let length = beats[0].count
        var template = [Double](repeating: 0, count: length)
        for beat in beats {
            for index in 0..<length { template[index] += beat[index] / Double(beats.count) }
        }
        let correlations = beats.map { correlation($0, template) }
        return (template, correlations.reduce(0, +) / Double(correlations.count))
    }
```

Append at the end of the file:

```swift
/// Compares average beats recorded at different sample rates.
nonisolated enum BeatShape {
    /// Resamples a beat to `count` points by linear interpolation.
    static func resampled(_ beat: [Double], to count: Int) -> [Double] {
        guard beat.count > 1, count > 1 else { return beat }
        return (0..<count).map { index in
            let position = Double(index) * Double(beat.count - 1) / Double(count - 1)
            let lower = Int(position)
            let upper = min(lower + 1, beat.count - 1)
            let fraction = position - Double(lower)
            return beat[lower] * (1 - fraction) + beat[upper] * fraction
        }
    }

    /// Correlation (−1…1) of two average beats, after bringing them to the same length.
    static func similarity(_ a: [Double], _ b: [Double]) -> Double {
        BeatDetector.correlation(resampled(a, to: 64), resampled(b, to: 64))
    }
}
```

- [ ] **Step 5: Run the tests**

Run with `-only-testing:ECGTests/SignalToolsTests`, then with `-only-testing:ECGTests/BeatDetectorTests`. Expected: all pass. The beat detector tests still pass because the samples are unchanged and `BeatAnalysis` only gained fields.

If `aLooseElectrodeSpoilsOnlyItsLeads` fails because a spoiled lead still looks like a heartbeat:
1. Raise `looseElectrodeNoise` to `1.0`.
2. Run again.
3. Say so in the commit message.

- [ ] **Step 6: Commit**

```bash
git add ECG/Signal/SyntheticECGSignal.swift ECG/Signal/BeatDetector.swift ECGTests/SignalToolsTests.swift
git commit -m "Simulate vest leads and expose average beats for comparison"
```

---

### Task 3: CSV parser

**Files:**
- Create: `ECG/Signal/ECGCSVParser.swift`
- Test: `ECGTests/ECGCSVParserTests.swift`

**Interfaces:**
- **Consumes:** `ECGRecording`, `ECGChannel`, `ECGLead` (Task 1).
- **Produces:**
  - `ECGCSVParser.parse(_ text: String, name: String, device: RecordingDevice, startDate: Date = .now) throws -> ECGRecording`
  - `ECGFileError` (`LocalizedError`, `Equatable`): `.empty`, `.noKnownColumns`, `.noSampleRate`, `.unevenRow(line:)`, `.notANumber(line:)`

- [ ] **Step 1: Write the failing test**

Create `ECGTests/ECGCSVParserTests.swift`:

```swift
import Foundation
import Testing
@testable import ECG

struct ECGCSVParserTests {
    private func parse(_ text: String) throws -> ECGRecording {
        try ECGCSVParser.parse(text, name: "test.csv", device: .vest, startDate: Date(timeIntervalSince1970: 0))
    }

    @Test func readsLeadColumnsAndSettings() throws {
        let r = try parse("# sampleRate=500\n# device=RCBE vest v1\nI,II,V1\n0.1,0.2,0.3\n0.4,0.5,0.6\n")
        #expect(r.storedLeads == [.i, .ii, .v1])
        #expect(r.channel(.ii)?.waveform.samples == [0.2, 0.5])
        #expect(r.channel(.i)?.waveform.sampleRate == 500)
        #expect(r.deviceModel == "RCBE vest v1")
        #expect(r.device == .vest)
    }

    @Test func usesTheFileNameWhenNoDeviceIsGiven() throws {
        #expect(try parse("# sampleRate=500\nI\n0.1\n").deviceModel == "test.csv")
    }

    @Test func convertsMicrovolts() throws {
        let r = try parse("# sampleRate=500\n# units=uV\nII\n1000\n-500\n")
        #expect(r.channel(.ii)?.waveform.samples == [1, -0.5])
    }

    @Test func derivesTheSampleRateFromATimeColumn() throws {
        let r = try parse("time,II\n0,0.1\n0.004,0.2\n0.008,0.3\n")
        #expect(abs((r.channel(.ii)?.waveform.sampleRate ?? 0) - 250) < 0.001)
        #expect(r.storedLeads == [.ii])
    }

    @Test func turnsElectrodeColumnsIntoLeads() throws {
        let r = try parse("# sampleRate=500\nRA,LA,LL,V1,RL\n0,1,2,3,9\n")
        #expect(r.channel(.i)?.waveform.samples == [1])
        #expect(r.channel(.ii)?.waveform.samples == [2])
        #expect(r.channel(.v1)?.waveform.samples == [2])
        #expect(r.storedLeads == [.i, .ii, .v1])
    }

    @Test func readsPhysioNetExports() throws {
        var lines = ["'Elapsed time','MLII','V5'", "'hh:mm:ss.mmm','mV','uV'"]
        for index in 0...360 {
            lines.append(String(format: "'0:%06.3f',%.3f,%.1f", Double(index) / 360, 0.5, 250.0))
        }
        let r = try parse(lines.joined(separator: "\n"))
        #expect(r.storedLeads == [.ii, .v5])
        #expect(abs((r.channel(.ii)?.waveform.sampleRate ?? 0) - 360) < 0.01)
        #expect(r.channel(.v5)?.waveform.samples.first == 0.25)
    }

    @Test func acceptsLeadNameVariants() throws {
        let r = try parse("# sampleRate=500\nLead I,aVF,v2\n1,2,3\n")
        #expect(r.storedLeads == [.i, .aVF, .v2])
    }

    @Test func toleratesExcelAndWindowsFiles() throws {
        let r = try parse("\u{FEFF}# sampleRate=500\r\nI;II;\r\n0,1;0,2;\r\n")
        #expect(r.storedLeads == [.i, .ii])
        #expect(r.channel(.ii)?.waveform.samples == [0.2])
    }

    @Test func rejectsFilesItCannotRead() {
        #expect(throws: ECGFileError.empty) { try parse("") }
        #expect(throws: ECGFileError.empty) { try parse("# sampleRate=500\nI,II\n") }
        #expect(throws: ECGFileError.noKnownColumns) { try parse("# sampleRate=500\nfoo,bar\n1,2\n") }
        #expect(throws: ECGFileError.noSampleRate) { try parse("I,II\n1,2\n") }
        #expect(throws: ECGFileError.unevenRow(line: 4)) { try parse("# sampleRate=500\nI,II\n1,2\n3\n") }
        #expect(throws: ECGFileError.notANumber(line: 3)) { try parse("# sampleRate=500\nI\nabc\n") }
    }
}
```

Note on `toleratesExcelAndWindowsFiles`: a European Excel uses `;` between values and `,` as the decimal mark. The parser accepts a comma decimal mark only when the delimiter is `;`.

- [ ] **Step 2: Run the test to verify it fails**

Run with `-only-testing:ECGTests/ECGCSVParserTests`. Expected: the build fails with `cannot find 'ECGCSVParser' in scope`.

- [ ] **Step 3: Write the parser**

Create `ECG/Signal/ECGCSVParser.swift`:

```swift
import Foundation

/// Why a file couldn't be read. Shown to the facilitator.
nonisolated enum ECGFileError: LocalizedError, Equatable {
    case empty
    case noKnownColumns
    case noSampleRate
    case unevenRow(line: Int)
    case notANumber(line: Int)

    var errorDescription: String? {
        switch self {
        case .empty: String(localized: "The file has no samples.")
        case .noKnownColumns: String(localized: "No ECG columns found. Name them I, II, III, aVR, aVL, aVF, V1–V6, or RA, LA, LL, V1.")
        case .noSampleRate: String(localized: "Add \"# sampleRate=500\" at the top, or a time column.")
        case .unevenRow(let line): String(localized: "Line \(line) has a different number of values than the header.")
        case .notANumber(let line): String(localized: "Line \(line) has a value that isn't a number.")
        }
    }
}

/// Reads an ECG from CSV:
///
/// ```
/// # sampleRate=500       required unless there is a time column
/// # units=mV             mV (default), uV or V
/// # device=RCBE vest v1  optional, shown to the doctor
/// I,II,V1                lead names, or electrodes RA,LA,LL,V1
/// 0.012,0.034,-0.010
/// ```
///
/// Also reads CSV exported from PhysioNet (quoted headers, a units row, an "Elapsed time" column)
/// and files saved by Excel (a byte-order mark, CRLF, `;` with decimal commas).
nonisolated enum ECGCSVParser {
    private enum Column: Equatable {
        case time
        case lead(ECGLead)
        case electrode(Electrode)
        case ignored

        init(_ title: String) {
            var key = title.uppercased().replacingOccurrences(of: " ", with: "")
            if key.hasPrefix("LEAD") { key.removeFirst(4) }
            switch key {
            case "TIME", "T", "SECONDS", "ELAPSEDTIME": self = .time
            case "RA": self = .electrode(.ra)
            case "LA": self = .electrode(.la)
            case "LL": self = .electrode(.ll)
            case "I", "MLI": self = .lead(.i)
            case "II", "MLII": self = .lead(.ii)
            case "III", "MLIII": self = .lead(.iii)
            case "AVR": self = .lead(.aVR)
            case "AVL": self = .lead(.aVL)
            case "AVF": self = .lead(.aVF)
            case "V1": self = .lead(.v1)
            case "V2": self = .lead(.v2)
            case "V3": self = .lead(.v3)
            case "V4": self = .lead(.v4)
            case "V5": self = .lead(.v5)
            case "V6": self = .lead(.v6)
            default: self = .ignored
            }
        }
    }

    static func parse(_ text: String, name: String, device: RecordingDevice, startDate: Date = .now) throws -> ECGRecording {
        let normalized = text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var sampleRate: Double?
        var fileScale = 1.0
        var deviceModel: String?
        var header: [Column]?
        var columnScales: [Double]?
        var delimiter: Character = ","
        var rows: [(line: Int, cells: [String])] = []

        for (offset, rawLine) in normalized.components(separatedBy: "\n").enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#") {
                let setting = line.dropFirst().split(separator: "=", maxSplits: 1)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                guard setting.count == 2 else { continue }
                switch setting[0].lowercased() {
                case "samplerate": sampleRate = Double(setting[1])
                case "units": fileScale = unitScale(setting[1]) ?? 1
                case "device": deviceModel = setting[1]
                default: break
                }
                continue
            }
            if header == nil {
                delimiter = line.contains(";") ? ";" : (line.contains("\t") ? "\t" : ",")
                header = cells(of: line, delimiter: delimiter).map(Column.init)
                continue
            }
            let lineCells = cells(of: line, delimiter: delimiter)
            // PhysioNet puts a row of units under the header, e.g. 'hh:mm:ss.mmm','mV','mV'.
            let isUnitsRow = rows.isEmpty && columnScales == nil
                && lineCells.contains { unitScale($0) != nil }
                && lineCells.allSatisfy { number($0, delimiter: delimiter) == nil && seconds(fromTime: $0) == nil }
            if isUnitsRow {
                columnScales = lineCells.map { unitScale($0) ?? fileScale }
                continue
            }
            rows.append((offset + 1, lineCells))
        }

        guard let header, !rows.isEmpty else { throw ECGFileError.empty }

        var values = [[Double]](repeating: [], count: header.count)
        for (line, cells) in rows {
            guard cells.count == header.count else { throw ECGFileError.unevenRow(line: line) }
            for (index, column) in header.enumerated() where column != .ignored {
                if column == .time {
                    guard let time = number(cells[index], delimiter: delimiter) ?? seconds(fromTime: cells[index]) else {
                        throw ECGFileError.notANumber(line: line)
                    }
                    values[index].append(time)
                } else {
                    guard let value = number(cells[index], delimiter: delimiter) else {
                        throw ECGFileError.notANumber(line: line)
                    }
                    let scale = columnScales.flatMap { index < $0.count ? $0[index] : nil } ?? fileScale
                    values[index].append(value * scale)
                }
            }
        }

        let electrodeMode = [Electrode.ra, .la, .ll].allSatisfy { header.contains(.electrode($0)) }
        let hasLeads = header.contains { if case .lead = $0 { true } else { false } }
        guard electrodeMode || hasLeads else { throw ECGFileError.noKnownColumns }

        if sampleRate == nil, let timeIndex = header.firstIndex(of: .time) {
            let times = values[timeIndex]
            if times.count > 1, let first = times.first, let last = times.last, last > first {
                sampleRate = Double(times.count - 1) / (last - first)
            }
        }
        guard let sampleRate, sampleRate > 0 else { throw ECGFileError.noSampleRate }

        func trace(_ column: Column) -> [Double]? {
            header.firstIndex(of: column).map { values[$0] }
        }
        func channel(_ lead: ECGLead, _ samples: [Double]) -> ECGChannel {
            ECGChannel(lead: lead, waveform: Waveform(samples: samples.map { Float($0) }, sampleRate: sampleRate))
        }

        var channels: [ECGChannel] = []
        if electrodeMode, let ra = trace(.electrode(.ra)), let la = trace(.electrode(.la)), let ll = trace(.electrode(.ll)) {
            channels.append(channel(.i, zip(la, ra).map { $0 - $1 }))
            channels.append(channel(.ii, zip(ll, ra).map { $0 - $1 }))
            // The V1 electrode is measured against the average of the limb electrodes.
            if let v1 = trace(.lead(.v1)) {
                channels.append(channel(.v1, v1.indices.map { v1[$0] - (ra[$0] + la[$0] + ll[$0]) / 3 }))
            }
        } else {
            for (index, column) in header.enumerated() {
                if case .lead(let lead) = column, !channels.contains(where: { $0.lead == lead }) {
                    channels.append(channel(lead, values[index]))
                }
            }
        }

        return ECGRecording(
            device: device,
            deviceModel: deviceModel ?? name,
            startDate: startDate,
            channels: channels
        )
    }

    private static func cells(of line: String, delimiter: Character) -> [String] {
        line.split(separator: delimiter, omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
        }
    }

    /// A number, allowing a decimal comma when values are separated by `;`.
    private static func number(_ text: String, delimiter: Character) -> Double? {
        if let value = Double(text) { return value }
        guard delimiter == ";" else { return nil }
        return Double(text.replacingOccurrences(of: ",", with: "."))
    }

    /// mV is 1. Nil when the text isn't a unit we know.
    private static func unitScale(_ text: String) -> Double? {
        switch text.lowercased() {
        case "mv": 1
        case "uv", "µv", "μv": 0.001
        case "v": 1000
        default: nil
        }
    }

    /// "0:00.003" or "1:02:03.5" in seconds.
    private static func seconds(fromTime text: String) -> Double? {
        let parts = text.split(separator: ":")
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part) else { return nil }
            total = total * 60 + value
        }
        return total
    }
}
```

The trailing `;` in the Excel test makes a third, empty header cell. That column is `.ignored`, and every row has the same three cells, so it's skipped.

- [ ] **Step 4: Run the test to verify it passes**

Run with `-only-testing:ECGTests/ECGCSVParserTests`. Expected: 9 tests pass.

- [ ] **Step 5: Commit**

```bash
git add ECG/Signal/ECGCSVParser.swift ECGTests/ECGCSVParserTests.swift
git commit -m "Read ECG recordings from CSV files"
```

---

### Task 4: Signal check for any recording

**Files:**
- Create: `ECG/Signal/RecordingQualityCheck.swift`
- Create: `ECGTests/TestRecordings.swift` (shared test helpers)
- Test: `ECGTests/RecordingQualityCheckTests.swift`

**Interfaces:**
- **Consumes:** `ECGRecording` (Task 1), `SyntheticECGSignal.vestChannels`, `BeatDetector`, `BeatAnalysis` (Task 2).
- **Produces:**
  - `ChannelQuality` (`.usable .flat .clipped .noisy`)
  - `QualityReport(failedLayer:looseElectrodes:channelQuality:bestLead:beats:)`
  - `RecordingQualityCheck`:
    - `evaluate(_:) -> QualityReport`
    - `assess(_ waveform:) -> (ChannelQuality, BeatAnalysis)`
    - `looseElectrodes(badLeads:) -> [Electrode]`
    - `judgedLeads(of:)`
    - constants `minimumBeats`, `minimumShapeConsistency`, `plausibleHeartRate`, `minimumDuration`
  - Test helpers `testStart`, `syntheticVest(heartRate:seconds:irregular:noise:loose:contact:)` and `syntheticWatch(heartRate:rhythm:deviceHeartRate:irregular:noise:heartbeat:seconds:)`.

- [ ] **Step 1: Write the test helpers**

Create `ECGTests/TestRecordings.swift`:

```swift
import Foundation
@testable import ECG

let testStart = Date(timeIntervalSince1970: 1_000_000)

/// A simulated vest recording with leads I, II and V1.
func syntheticVest(
    heartRate: Double = 100,
    seconds: Double = 30,
    irregular: Bool = false,
    noise: Double = 0.01,
    loose: Set<Electrode> = [],
    contact: [Electrode: Bool]? = nil
) -> ECGRecording {
    ECGRecording(
        device: .vest,
        deviceModel: "Test vest",
        startDate: testStart,
        channels: SyntheticECGSignal.vestChannels(
            heartRate: heartRate,
            seconds: seconds,
            irregular: irregular,
            noise: noise,
            looseElectrodes: loose
        ),
        electrodeContact: contact
    )
}

/// A simulated Apple Watch recording: lead I at 512 Hz with Apple's reading.
func syntheticWatch(
    heartRate: Double = 100,
    rhythm: DeviceRhythm = .sinusRhythm,
    deviceHeartRate: Double? = nil,
    irregular: Bool = false,
    noise: Double = 0.01,
    heartbeat: Bool = true,
    seconds: Double = 30
) -> ECGRecording {
    let sampleRate = 512.0
    let samples = SyntheticECGSignal.samples(
        heartRate: heartRate,
        seconds: seconds,
        sampleRate: sampleRate,
        irregular: irregular,
        noise: noise,
        heartbeat: heartbeat
    )
    return ECGRecording(
        device: .appleWatch,
        deviceModel: "Test watch",
        startDate: testStart,
        channels: [ECGChannel(lead: .i, waveform: Waveform(samples: samples, sampleRate: sampleRate))],
        deviceInterpretation: DeviceInterpretation(rhythm: rhythm, heartRate: deviceHeartRate)
    )
}
```

- [ ] **Step 2: Write the failing test**

Create `ECGTests/RecordingQualityCheckTests.swift`:

```swift
import Foundation
import Testing
@testable import ECG

struct RecordingQualityCheckTests {
    // MARK: Vest

    @Test func cleanVestRecordingPasses() {
        let report = RecordingQualityCheck.evaluate(syntheticVest())
        #expect(report.failedLayer == nil)
        #expect(report.looseElectrodes.isEmpty)
        #expect(report.bestLead == .ii)
        #expect(abs((report.beats.heartRate ?? 0) - 100) < 4)
        #expect(Set(report.channelQuality.keys) == [.i, .ii, .iii, .v1])
    }

    @Test(arguments: [
        (Electrode.ra, [Electrode.ra]),
        (.la, [.la]),
        (.ll, [.ll]),
        (.v1, [.v1]),
    ])
    func aLooseElectrodeIsNamed(loose: Electrode, expected: [Electrode]) {
        let report = RecordingQualityCheck.evaluate(syntheticVest(loose: [loose]))
        #expect(report.failedLayer == .electrodes)
        #expect(report.looseElectrodes == expected)
    }

    @Test func twoLooseElectrodesNameEveryLimbElectrodeInVestOrder() {
        let report = RecordingQualityCheck.evaluate(syntheticVest(loose: [.ra, .la]))
        #expect(report.failedLayer == .electrodes)
        #expect(report.bestLead == .v1)
        #expect(report.looseElectrodes == [.ra, .la, .rl, .ll])
    }

    @Test func aLooseReferenceSpoilsEverything() {
        #expect(RecordingQualityCheck.evaluate(syntheticVest(loose: [.rl])).failedLayer == .looksLikeECG)
    }

    @Test(arguments: [
        (Set<ECGLead>([.i, .ii]), [Electrode.ra]),
        ([.i, .iii], [.la]),
        ([.ii, .iii], [.ll]),
        ([.v1], [.v1]),
        ([.i, .ii, .v1], [.ra]),
        ([.i, .ii, .iii], [.ra, .la, .rl, .ll]),
        ([.i], [.ra, .la]),
        ([.ii], [.ra, .ll]),
        ([.iii], [.la, .ll]),
        ([], []),
    ])
    func badLeadsPointToAnElectrode(bad: Set<ECGLead>, expected: [Electrode]) {
        #expect(RecordingQualityCheck.looseElectrodes(badLeads: bad) == expected)
    }

    @Test func noisyVestDoesNotLookLikeAnECG() {
        #expect(RecordingQualityCheck.evaluate(syntheticVest(noise: 0.6)).failedLayer == .looksLikeECG)
    }

    @Test func shortVestRecordingIsNotClearEnough() {
        #expect(RecordingQualityCheck.evaluate(syntheticVest(seconds: 15)).failedLayer == .electrodes)
    }

    @Test func contactReportedByTheVestCounts() {
        let report = RecordingQualityCheck.evaluate(syntheticVest(contact: [.v1: false, .ra: true]))
        #expect(report.failedLayer == .electrodes)
        #expect(report.looseElectrodes == [.v1])
    }

    // MARK: Single channels

    @Test func flatChannelIsFlat() {
        let flat = Waveform(samples: Array(repeating: 0.01, count: 15_000), sampleRate: 500)
        #expect(RecordingQualityCheck.assess(flat).0 == .flat)
    }

    @Test func saturatedChannelIsClipped() {
        let clipped = SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500).map { min($0, 0.5) }
        #expect(RecordingQualityCheck.assess(Waveform(samples: clipped, sampleRate: 500)).0 == .clipped)
    }

    // MARK: Apple Watch

    @Test func cleanWatchRecordingPasses() {
        #expect(RecordingQualityCheck.evaluate(syntheticWatch()).failedLayer == nil)
    }

    @Test func watchNoiseDoesNotLookLikeAnECG() {
        let report = RecordingQualityCheck.evaluate(syntheticWatch(rhythm: .inconclusivePoorReading, noise: 0.4, heartbeat: false))
        #expect(report.failedLayer == .looksLikeECG)
    }

    @Test func poorWatchReadingIsNotClearEnough() {
        let report = RecordingQualityCheck.evaluate(syntheticWatch(rhythm: .inconclusivePoorReading))
        #expect(report.failedLayer == .electrodes)
        #expect(report.looseElectrodes.isEmpty)
    }

    @Test func shortWatchRecordingIsNotClearEnough() {
        #expect(RecordingQualityCheck.evaluate(syntheticWatch(seconds: 15)).failedLayer == .electrodes)
    }

    @Test func irregularRhythmStillCountsAsAHeartbeat() {
        let recording = syntheticWatch(heartRate: 150, rhythm: .atrialFibrillation, irregular: true)
        #expect(RecordingQualityCheck.evaluate(recording).failedLayer == nil)
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run with `-only-testing:ECGTests/RecordingQualityCheckTests`. Expected: the build fails with `cannot find 'RecordingQualityCheck' in scope`.

- [ ] **Step 4: Write the check**

Create `ECG/Signal/RecordingQualityCheck.swift`:

```swift
import Foundation

/// How usable one channel is.
nonisolated enum ChannelQuality: Equatable, Sendable {
    case usable
    /// Almost no signal: the electrode is probably off the skin.
    case flat
    /// The signal sits at its limits: the amplifier is saturated.
    case clipped
    /// No regular heartbeat: movement or a loose electrode.
    case noisy
}

nonisolated struct QualityReport: Sendable {
    /// The first step that failed, or nil when the recording can be analysed.
    var failedLayer: SignalLayer?
    /// Electrodes that seem to be off the skin, in the order they're numbered on the vest.
    var looseElectrodes: [Electrode]
    var channelQuality: [ECGLead: ChannelQuality]
    /// The usable lead the beats come from.
    var bestLead: ECGLead?
    var beats: BeatAnalysis
}

/// The PRD's three-step signal check, for a recording from any device.
/// Whether a recording arrived at all is up to the source; this checks the signal itself.
nonisolated enum RecordingQualityCheck {
    static let minimumBeats = 10
    static let minimumShapeConsistency = 0.5
    static let plausibleHeartRate = 40.0...250.0
    static let minimumDuration: TimeInterval = 25
    /// Peak-to-peak below this, in mV, counts as flat.
    static let flatPeakToPeak: Float = 0.05
    /// More samples than this at the very top or bottom counts as clipped.
    static let clippedFraction = 0.01

    static func evaluate(_ recording: ECGRecording) -> QualityReport {
        var quality: [ECGLead: ChannelQuality] = [:]
        var analyses: [ECGLead: BeatAnalysis] = [:]
        for lead in judgedLeads(of: recording) {
            guard let channel = recording.channel(lead) else { continue }
            let (channelQuality, beats) = assess(channel.waveform)
            quality[lead] = channelQuality
            analyses[lead] = beats
        }

        let bestLead = ECGLead.preference.first { quality[$0] == .usable }
        let fallbackBeats = recording.primaryChannel.flatMap { analyses[$0.lead] } ?? .empty
        guard let bestLead else {
            return QualityReport(failedLayer: .looksLikeECG, looseElectrodes: [], channelQuality: quality, bestLead: nil, beats: fallbackBeats)
        }

        let badLeads = Set(quality.filter { $0.value != .usable }.keys)
        var loose = recording.device == .vest ? looseElectrodes(badLeads: badLeads) : []
        for (electrode, touching) in recording.electrodeContact ?? [:] where !touching && !loose.contains(electrode) {
            loose.append(electrode)
        }
        loose.sort { $0.number < $1.number }

        let clearEnough = badLeads.isEmpty
            && loose.isEmpty
            && recording.duration >= minimumDuration
            && recording.deviceInterpretation?.rhythm != .inconclusivePoorReading
        return QualityReport(
            failedLayer: clearEnough ? nil : .electrodes,
            looseElectrodes: loose,
            channelQuality: quality,
            bestLead: bestLead,
            beats: analyses[bestLead] ?? fallbackBeats
        )
    }

    /// The stored leads, plus the limb leads that can be derived: III shows whether LA or LL is loose.
    static func judgedLeads(of recording: ECGRecording) -> [ECGLead] {
        var leads = recording.storedLeads
        for lead in [ECGLead.i, .ii, .iii] where !leads.contains(lead) && recording.channel(lead) != nil {
            leads.append(lead)
        }
        return leads
    }

    static func assess(_ waveform: Waveform) -> (ChannelQuality, BeatAnalysis) {
        let samples = waveform.samples
        guard let low = samples.min(), let high = samples.max(), high - low >= flatPeakToPeak else {
            return (.flat, .empty)
        }
        let atLimits = samples.reduce(0) { count, sample in
            count + (sample >= high - 1e-4 || sample <= low + 1e-4 ? 1 : 0)
        }
        if Double(atLimits) / Double(samples.count) > clippedFraction {
            return (.clipped, .empty)
        }
        let beats = BeatDetector.analyze(samples, sampleRate: waveform.sampleRate)
        let looksLikeHeartbeat = beats.beatCount >= minimumBeats
            && (beats.shapeConsistency ?? 0) >= minimumShapeConsistency
            && beats.heartRate.map(plausibleHeartRate.contains) == true
        return (looksLikeHeartbeat ? .usable : .noisy, beats)
    }

    /// Which electrode is off the skin, from the leads that are bad. Limb leads are judged first,
    /// because V1 is measured against the average of RA, LA and LL and suffers whenever one is loose.
    static func looseElectrodes(badLeads: Set<ECGLead>) -> [Electrode] {
        let limb = badLeads.intersection(ECGLead.limbLeads)
        if limb.isEmpty { return badLeads.contains(.v1) ? [.v1] : [] }
        if limb == [.i, .ii] { return [.ra] }
        if limb == [.i, .iii] { return [.la] }
        if limb == [.ii, .iii] { return [.ll] }
        if limb == [.i] { return [.ra, .la] }
        if limb == [.ii] { return [.ra, .ll] }
        if limb == [.iii] { return [.la, .ll] }
        // All three: the reference, the vest not on, or more than one loose.
        return [.ra, .la, .rl, .ll]
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run with `-only-testing:ECGTests/RecordingQualityCheckTests`. Expected: all pass.

- [ ] **Step 6: Commit**

```bash
git add ECG/Signal/RecordingQualityCheck.swift ECGTests/TestRecordings.swift ECGTests/RecordingQualityCheckTests.swift
git commit -m "Check the signal of a recording from any device"
```

---

### Task 5: Analyzer

**Files:**
- Create: `ECG/Signal/RecordingAnalyzer.swift`
- Modify: `ECG/Signal/WatchRecording.swift` (move `AnalysisResult` and `HeartRateComparison` out)
- Modify: `ECG/Model/Models.swift` (`Baseline` gains `recording`)
- Test: `ECGTests/RecordingAnalyzerTests.swift`

**Interfaces:**
- **Consumes:** `QualityReport`, `RecordingQualityCheck` (Task 4), `BeatShape` (Task 2), test helpers (Task 4).
- **Produces:**
  - `AnalysisThresholds` (`.placeholder`)
  - `AnalysisResult(status:heartRate:reasons:)`, moved and unchanged
  - `nonisolated protocol RecordingAnalyzer: Sendable { var version: String { get }; func analyze(_:quality:baseline:) async -> AnalysisResult }`
  - `RuleBasedAnalyzer` (`version == "Prototype rules 0.2"`, `result(for:quality:baseline:)`, synchronous)
  - `BaselineComparison.make(recording:quality:baseline:) -> BaselineComparison?` (`lead`, `variability`, `baselineVariability`, `shapeSimilarity`)
  - `HeartRateComparison`, moved
  - `Baseline.recording: ECGRecording?`

- [ ] **Step 1: Write the failing test**

Create `ECGTests/RecordingAnalyzerTests.swift`:

```swift
import Foundation
import Testing
@testable import ECG

struct RecordingAnalyzerTests {
    private let analyzer = RuleBasedAnalyzer()

    private func baseline(_ heartRate: Int = 100, recording: ECGRecording? = nil) -> Baseline {
        Baseline(recordedAt: testStart, heartRate: heartRate, source: "Test", device: recording?.device ?? .vest, recording: recording)
    }

    private func result(_ recording: ECGRecording, baseline: Baseline) -> AnalysisResult {
        analyzer.result(for: recording, quality: RecordingQualityCheck.evaluate(recording), baseline: baseline)
    }

    // MARK: Device reading and heart rate (today's rules)

    @Test func sinusRhythmNearBaselineIsNoChange() {
        #expect(result(syntheticWatch(heartRate: 98, deviceHeartRate: 98), baseline: baseline()).status == .noChange)
        #expect(result(syntheticWatch(heartRate: 113, deviceHeartRate: 113), baseline: baseline()).status == .noChange)
    }

    @Test func atrialFibrillationIsAbnormal() {
        let recording = syntheticWatch(rhythm: .atrialFibrillation, deviceHeartRate: 100)
        #expect(result(recording, baseline: baseline()).status == .abnormal)
    }

    @Test(arguments: [DeviceRhythm.inconclusiveHighHeartRate, .inconclusiveLowHeartRate, .inconclusiveOther, .notSet])
    func inconclusiveIsUnsure(rhythm: DeviceRhythm) {
        #expect(result(syntheticWatch(rhythm: rhythm, deviceHeartRate: 100), baseline: baseline()).status == .unsure)
    }

    @Test(arguments: [117.0, 84.0])
    func heartRateCloseToTheThresholdIsUnsure(heartRate: Double) {
        #expect(result(syntheticWatch(heartRate: heartRate, deviceHeartRate: heartRate), baseline: baseline()).status == .unsure)
    }

    @Test(arguments: [125.0, 75.0])
    func largeHeartRateChangeIsAbnormal(heartRate: Double) {
        #expect(result(syntheticWatch(heartRate: heartRate, deviceHeartRate: heartRate), baseline: baseline()).status == .abnormal)
    }

    @Test func usesTheDetectedHeartRateWhenTheDeviceGivesNone() {
        #expect(result(syntheticWatch(heartRate: 140), baseline: baseline()).status == .abnormal)
    }

    @Test func reasonsNameTheClassificationAndHeartRate() {
        let reasons = result(syntheticWatch(heartRate: 125, deviceHeartRate: 125), baseline: baseline()).reasons
        #expect(reasons.contains("Apple Watch classification: Sinus rhythm"))
        #expect(reasons.contains("Heart rate 125 bpm vs baseline 100 bpm (+25%)"))
    }

    // MARK: Rhythm and beat shape against the baseline recording

    @Test func sameRhythmAndShapeAsTheBaselineIsNoChange() {
        let r = result(syntheticVest(heartRate: 98), baseline: baseline(100, recording: syntheticVest(heartRate: 100)))
        #expect(r.status == .noChange)
        #expect(r.reasons.contains { $0.hasPrefix("Lead II: beat shape matches the baseline") })
    }

    @Test func irregularRhythmAtTheSameRateNeedsTheDoctor() {
        let r = result(syntheticVest(heartRate: 100, irregular: true), baseline: baseline(100, recording: syntheticVest(heartRate: 100)))
        #expect(r.status.needsDoctor)
        #expect(r.reasons.contains { $0.contains("less regular than the baseline") })
    }

    @Test func aDifferentBeatShapeIsAbnormal() {
        let heart = SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500, noise: 0.01)
        let upsideDown = ECGRecording(device: .vest, startDate: testStart, channels: [
            ECGChannel(lead: .ii, waveform: Waveform(samples: heart.map { -$0 }, sampleRate: 500)),
        ])
        let r = result(upsideDown, baseline: baseline(100, recording: syntheticVest(heartRate: 100)))
        #expect(r.status == .abnormal)
        #expect(r.reasons.contains("Beat shape is very different from the baseline"))
    }

    @Test func comparesAWatchRecordingWithAVestBaselineOnLeadI() throws {
        let watch = syntheticWatch(heartRate: 100, deviceHeartRate: 100)
        let vestBaseline = baseline(100, recording: syntheticVest(heartRate: 100))
        let comparison = try #require(BaselineComparison.make(recording: watch, quality: RecordingQualityCheck.evaluate(watch), baseline: vestBaseline))
        #expect(comparison.lead == .i)
        #expect(comparison.shapeSimilarity > 0.95)
        #expect(result(watch, baseline: vestBaseline).status == .noChange)
    }

    @Test func noSharedLeadSkipsTheBaselineComparison() {
        let heart = SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 500, noise: 0.01)
        let v1Only = ECGRecording(device: .vest, startDate: testStart, channels: [
            ECGChannel(lead: .v1, waveform: Waveform(samples: heart, sampleRate: 500)),
        ])
        let watchBaseline = baseline(100, recording: syntheticWatch())
        #expect(BaselineComparison.make(recording: v1Only, quality: RecordingQualityCheck.evaluate(v1Only), baseline: watchBaseline) == nil)
        #expect(result(v1Only, baseline: watchBaseline).status == .noChange)
    }

    @Test func rhythmAndShapeRulesNeedABaselineRecording() {
        let r = result(syntheticVest(heartRate: 100, irregular: true), baseline: baseline(100))
        #expect(!r.reasons.contains { $0.contains("beat shape") })
    }

    @Test func analyzeGivesTheSameResultOffTheMainActor() async {
        let recording = syntheticWatch(heartRate: 125, deviceHeartRate: 125)
        let quality = RecordingQualityCheck.evaluate(recording)
        let r = await analyzer.analyze(recording, quality: quality, baseline: baseline())
        #expect(r.status == .abnormal)
        #expect(analyzer.version == "Prototype rules 0.2")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run with `-only-testing:ECGTests/RecordingAnalyzerTests`. Expected: the build fails because `RuleBasedAnalyzer` doesn't exist and `Baseline` has no `recording` argument.

- [ ] **Step 3: Give `Baseline` a recording**

In `ECG/Model/Models.swift`, add one property to `Baseline` after `var waveform: Waveform?`:

```swift
    /// The clinic recording itself.
    var recording: ECGRecording?
```

`waveform` stays until Task 7.

- [ ] **Step 4: Move `AnalysisResult` and `HeartRateComparison`**

In `ECG/Signal/WatchRecording.swift`, delete the `nonisolated struct AnalysisResult` and the `nonisolated enum HeartRateComparison` declarations. Both move unchanged into the new file below.

- [ ] **Step 5: Write the analyzer**

Create `ECG/Signal/RecordingAnalyzer.swift`:

```swift
import Foundation

/// Every number the rules use, in one place.
/// Placeholders until RSAB and the team agree on them. When in doubt, a rule says unsure.
nonisolated struct AnalysisThresholds: Sendable {
    /// Heart-rate change from the baseline that means abnormal.
    var heartRateAlert = 0.20
    /// Heart-rate change from the baseline that means unsure.
    var heartRateBorderline = 0.15
    /// Rise in beat-to-beat variability over the baseline's that means unsure (0.10 is 10 points).
    var variabilityBorderline = 0.10
    /// Rise that means abnormal.
    var variabilityAlert = 0.20
    /// Average-beat correlation with the baseline below which the result is unsure.
    var shapeBorderline = 0.85
    /// Below this, abnormal.
    var shapeAlert = 0.70

    static let placeholder = AnalysisThresholds()
}

nonisolated struct AnalysisResult: Sendable {
    let status: RecordingStatus
    let heartRate: Int
    /// Doctor-only.
    let reasons: [String]
}

/// Turns a checked recording into a result. The rules today; the ML model later, behind the same protocol.
nonisolated protocol RecordingAnalyzer: Sendable {
    /// Saved with each result, so the doctor knows which analysis produced it.
    var version: String { get }
    func analyze(_ recording: ECGRecording, quality: QualityReport, baseline: Baseline) async -> AnalysisResult
}

/// Prototype rules standing in for the ML model. Biased towards sensitivity: anything uncertain
/// becomes unsure, which tells the parent to contact the doctor. The worst status from all rules wins.
nonisolated struct RuleBasedAnalyzer: RecordingAnalyzer {
    var thresholds = AnalysisThresholds.placeholder

    var version: String { "Prototype rules 0.2" }

    /// Runs off the main actor: a 5-minute vest recording takes a moment.
    func analyze(_ recording: ECGRecording, quality: QualityReport, baseline: Baseline) async -> AnalysisResult {
        let analyzer = self
        return await Task.detached(priority: .userInitiated) {
            analyzer.result(for: recording, quality: quality, baseline: baseline)
        }.value
    }

    func result(for recording: ECGRecording, quality: QualityReport, baseline: Baseline) -> AnalysisResult {
        let beats = quality.beats
        let heartRate = Int((recording.deviceInterpretation?.heartRate ?? beats.heartRate ?? 0).rounded())
        var status = RecordingStatus.noChange
        var reasons: [String] = []

        // 1. The device's own reading.
        if let interpretation = recording.deviceInterpretation {
            reasons.append(String(localized: "\(recording.device.title) classification: \(interpretation.rhythm.doctorDescription)"))
            switch interpretation.rhythm {
            case .sinusRhythm:
                break
            case .atrialFibrillation:
                status = .abnormal
            case .inconclusiveLowHeartRate, .inconclusiveHighHeartRate, .inconclusivePoorReading, .inconclusiveOther, .notSet:
                status = .unsure
            }
        }

        // 2. Heart rate against the baseline.
        if baseline.heartRate > 0 {
            reasons.append(HeartRateComparison.reason(heartRate, baseline: baseline.heartRate))
            let change = abs(HeartRateComparison.change(heartRate, baseline: baseline.heartRate))
            if change >= thresholds.heartRateAlert {
                status = worse(status, .abnormal)
                reasons.append(String(localized: "Heart-rate change is above the \(Self.percent(thresholds.heartRateAlert))% alert threshold"))
            } else if change >= thresholds.heartRateBorderline {
                status = worse(status, .unsure)
                reasons.append(String(localized: "Heart-rate change is close to the alert threshold (\(Self.percent(thresholds.heartRateBorderline))–\(Self.percent(thresholds.heartRateAlert))%)"))
            }
        }

        if let variability = beats.rhythmVariability {
            reasons.append(String(localized: "\(beats.beatCount) beats detected, beat-to-beat variability \(Self.percent(variability))%"))
        }

        // 3 and 4. Rhythm and beat shape against the baseline recording, on a lead both have.
        if let comparison = BaselineComparison.make(recording: recording, quality: quality, baseline: baseline) {
            let lead = comparison.lead.rawValue
            reasons.append(String(localized: "Lead \(lead): beat-to-beat variability \(Self.percent(comparison.variability))% vs baseline \(Self.percent(comparison.baselineVariability))%"))
            let rise = comparison.variability - comparison.baselineVariability
            if rise >= thresholds.variabilityAlert {
                status = worse(status, .abnormal)
                reasons.append(String(localized: "Rhythm is much less regular than the baseline"))
            } else if rise >= thresholds.variabilityBorderline {
                status = worse(status, .unsure)
                reasons.append(String(localized: "Rhythm is less regular than the baseline"))
            }
            reasons.append(String(localized: "Lead \(lead): beat shape matches the baseline at \(Self.percent(comparison.shapeSimilarity))%"))
            if comparison.shapeSimilarity < thresholds.shapeAlert {
                status = worse(status, .abnormal)
                reasons.append(String(localized: "Beat shape is very different from the baseline"))
            } else if comparison.shapeSimilarity < thresholds.shapeBorderline {
                status = worse(status, .unsure)
                reasons.append(String(localized: "Beat shape differs from the baseline"))
            }
        }

        return AnalysisResult(status: status, heartRate: heartRate, reasons: reasons)
    }

    private static func percent(_ value: Double) -> Int {
        Int((value * 100).rounded())
    }

    private func worse(_ a: RecordingStatus, _ b: RecordingStatus) -> RecordingStatus {
        a.severity >= b.severity ? a : b
    }
}

/// Rhythm and beat shape of a recording next to the baseline recording, on one lead both have.
nonisolated struct BaselineComparison: Sendable {
    let lead: ECGLead
    let variability: Double
    let baselineVariability: Double
    /// Correlation of the two average beats (−1…1).
    let shapeSimilarity: Double

    /// Nil when the baseline has no recording or no usable lead is shared.
    static func make(recording: ECGRecording, quality: QualityReport, baseline: Baseline) -> BaselineComparison? {
        guard let reference = baseline.recording else { return nil }
        var candidates: [ECGLead] = []
        for lead in [quality.bestLead].compactMap({ $0 }) + ECGLead.preference where !candidates.contains(lead) {
            candidates.append(lead)
        }
        for lead in candidates where quality.channelQuality[lead] == .usable {
            guard let channel = recording.channel(lead), let referenceChannel = reference.channel(lead) else { continue }
            let beats = BeatDetector.analyze(channel.waveform.samples, sampleRate: channel.waveform.sampleRate)
            let referenceBeats = BeatDetector.analyze(referenceChannel.waveform.samples, sampleRate: referenceChannel.waveform.sampleRate)
            guard let variability = beats.rhythmVariability,
                  let baselineVariability = referenceBeats.rhythmVariability,
                  let shape = beats.averageBeat,
                  let baselineShape = referenceBeats.averageBeat else { continue }
            return BaselineComparison(
                lead: lead,
                variability: variability,
                baselineVariability: baselineVariability,
                shapeSimilarity: BeatShape.similarity(shape, baselineShape)
            )
        }
        return nil
    }
}

nonisolated enum HeartRateComparison {
    static func change(_ heartRate: Int, baseline: Int) -> Double {
        guard baseline > 0 else { return 0 }
        return Double(heartRate - baseline) / Double(baseline)
    }

    static func reason(_ heartRate: Int, baseline: Int) -> String {
        let percent = Int((change(heartRate, baseline: baseline) * 100).rounded())
        let signed = percent > 0 ? "+\(percent)" : "\(percent)"
        return String(localized: "Heart rate \(heartRate) bpm vs baseline \(baseline) bpm (\(signed)%)")
    }
}
```

- [ ] **Step 6: Run the tests**

Run with `-only-testing:ECGTests/RecordingAnalyzerTests`, then the whole `-only-testing:ECGTests`. Expected: everything passes; the old `WatchAnalyzerTests` still pass.

- [ ] **Step 7: Commit**

```bash
git add ECG/Signal/RecordingAnalyzer.swift ECG/Signal/WatchRecording.swift ECG/Model/Models.swift ECGTests/RecordingAnalyzerTests.swift
git commit -m "Analyse any recording against the baseline's rhythm and beat shape"
```

---

### Task 6: Sources, the simulated vest, files and bundled samples

**Files:**
- Create: `ECG/Signal/ECGSource.swift`
- Create: `ECG/Signal/SimulatedVestSource.swift`
- Create: `ECG/Signal/FileECGSource.swift`
- Create: `scripts/make_sample_recordings.py`
- Create (generated): `ECG/Samples/sample-normal.csv`, `ECG/Samples/sample-loose.csv`, `ECG/Samples/sample-irregular.csv`
- Test: `ECGTests/ECGSourceTests.swift`

**Interfaces:**
- **Consumes:** Tasks 1–5.
- **Produces:**
  - `protocol ECGSource: AnyObject { var device: RecordingDevice { get }; func prepare() async throws; func nextRecording(after: Date, timeout: Duration) async throws -> ECGRecording? }`
  - `protocol ECGStatusReporting: ECGSource { var reportsHeartbeat: Bool { get }; func statusUpdates() -> AsyncStream<DeviceStatus> }`
  - `protocol ECGRecordingControl: ECGSource { func startRecording(duration: Duration) async throws }`
  - `DeviceStatus(isConnected:electrodeContact:heartbeatDetected:isRecording:movementDetected:)`, all fields defaulted
  - `SourceCapabilities(reportsStatus:controlsRecording:)` and `ECGSource.capabilities`
  - `ECGSourceError` (`.healthUnavailable .deviceNotFound .noFileChosen .unreadableFile(String)`)
  - `SourceMode` (`.real .simulated .file`, `title(for:)`, `available(for:)`, `platformDefault(for:)`)
  - `SimulationSettings(scenario:looseElectrode:restingHeartRate:stepDelay:)`
  - `Duration.inSeconds`
  - `SimulatedVestSource(settings:)`, with:
    - static `checkTimeline(for:looseElectrode:)`, `recordingTimeline(for:looseElectrode:)`, `recording(for:looseElectrode:restingHeartRate:seconds:endingAt:)`
    - `shortestRecording`
  - `FileECGSource(device:file:)`
  - `LoadedRecording(name:recording:)` and `LoadedRecording.read(from:device:)`
  - `SampleRecording` (`.normal .looseElectrode .irregular`, `title`, `load(as:bundle:)`)

- [ ] **Step 1: Generate the bundled samples**

Create `scripts/make_sample_recordings.py`:

```python
#!/usr/bin/env python3
"""Writes the CSV recordings bundled with the app (ECG/Samples).

Uses the same heartbeat model as ECG/Signal/SyntheticECGSignal.swift, so the normal sample
matches the demo child's baseline. Run from the repo root: python3 scripts/make_sample_recordings.py
"""
import math
import random
from pathlib import Path

WAVES = [(-0.16, 0.12, 0.022), (-0.03, -0.12, 0.009), (0.0, 1.0, 0.011), (0.03, -0.25, 0.01), (0.24, 0.28, 0.04)]
LEADS = [("I", 0.6), ("II", 1.0), ("V1", -0.5)]
RATE = 250
SECONDS = 30
LOOSE_NOISE = 0.6
OUT = Path(__file__).resolve().parent.parent / "ECG" / "Samples"


def beat_times(heart_rate, end, irregular):
    interval = 60 / heart_rate
    times, t, beat = [], 0.35, 0
    while t < end:
        times.append(t)
        jitter = 0.35 * math.sin(beat * 2.7 + 1.3) if irregular else 0.03 * math.sin(beat * 1.9)
        t += interval * (1 + jitter)
        beat += 1
    return times


def heart(heart_rate, irregular):
    beats = beat_times(heart_rate, SECONDS + 1, irregular)
    samples = []
    for index in range(SECONDS * RATE):
        t = index / RATE
        voltage = sum(
            height * math.exp(-((t - beat - offset) ** 2) / (2 * width * width))
            for beat in beats if abs(t - beat) < 0.5
            for (offset, height, width) in WAVES
        )
        samples.append(voltage + 0.05 * math.sin(2 * math.pi * 0.25 * t))
    return samples


def write(name, heart_rate, irregular=False, loose=None, seed=1):
    rng = random.Random(seed)

    def electrode(code):
        return rng.uniform(-LOOSE_NOISE, LOOSE_NOISE) if loose == code else 0.0

    lines = [f"# sampleRate={RATE}", "# units=mV", "# device=Sample vest recording", ",".join(n for n, _ in LEADS)]
    for v in heart(heart_rate, irregular):
        ra, la, ll, v1 = electrode("RA"), electrode("LA"), electrode("LL"), electrode("V1")
        extra = {"I": la - ra, "II": ll - ra, "V1": v1}
        values = [scale * v + extra[lead] + rng.uniform(-0.01, 0.01) for lead, scale in LEADS]
        lines.append(",".join(f"{x:.4f}" for x in values))
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{name}.csv").write_text("\n".join(lines) + "\n")


write("sample-normal", 102)
write("sample-loose", 102, loose="LA")
write("sample-irregular", 150, irregular=True)
```

Run it with `python3 scripts/make_sample_recordings.py && ls -la ECG/Samples`. Expected: three CSV files of about 170 KB each.

- [ ] **Step 2: Write the failing test**

Create `ECGTests/ECGSourceTests.swift`:

```swift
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

    @Test func movementIsReportedDuringTheRecording() {
        let timeline = SimulatedVestSource.recordingTimeline(for: .movementDuringRecording, looseElectrode: .la)
        #expect(timeline.contains { $0.status.movementDetected && $0.fraction == 0.4 })
    }

    @Test func lostSignalStopsTheRecording() throws {
        let timeline = SimulatedVestSource.recordingTimeline(for: .signalLostDuringRecording, looseElectrode: .la)
        #expect(try #require(timeline.first).status.isRecording)
        let last = try #require(timeline.last)
        #expect(!last.status.isRecording)
        #expect(last.fraction == 0.4)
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
        let vest = SimulatedVestSource(settings: fast(.signalLostDuringRecording))
        try await vest.startRecording(duration: .milliseconds(50))
        var updates: [DeviceStatus] = []
        for await status in vest.statusUpdates() { updates.append(status) }
        #expect(updates.first?.isRecording == true)
        #expect(updates.last?.isRecording == false)
        var next: [DeviceStatus] = []
        for await status in vest.statusUpdates() { next.append(status) }
        #expect(next.count == 7, "The next stream is the live check again")
    }

    @Test func vestRecordingsAreLongEnoughToAnalyse() async throws {
        let vest = SimulatedVestSource(settings: fast())
        try await vest.startRecording(duration: .seconds(3))
        let recording = try #require(try await vest.nextRecording(after: .distantPast, timeout: .seconds(1)))
        #expect(recording.duration == SimulatedVestSource.shortestRecording)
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
```

- [ ] **Step 3: Run the test to verify it fails**

Run with `-only-testing:ECGTests/ECGSourceTests`. Expected: the build fails with `cannot find 'SimulatedVestSource' in scope`.

- [ ] **Step 4: Write the protocols**

Create `ECG/Signal/ECGSource.swift`:

```swift
import Foundation

/// Any device or file an ECG comes from. A new device needs only its own adapter;
/// the screens, the signal check and the analysis stay the same.
protocol ECGSource: AnyObject {
    /// What the child wears.
    var device: RecordingDevice { get }
    /// Permissions, pairing, connecting. Throws `ECGSourceError`.
    func prepare() async throws
    /// Waits for the first recording that starts after `date`. Nil if none arrives within `timeout`.
    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording?
}

/// Optional: the device reports its state live. The flow then shows the live check.
protocol ECGStatusReporting: ECGSource {
    /// Whether `DeviceStatus.heartbeatDetected` is reported, so the live check can show that row.
    var reportsHeartbeat: Bool { get }
    func statusUpdates() -> AsyncStream<DeviceStatus>
}

/// Optional: the app starts the recording. The flow then shows the countdown.
protocol ECGRecordingControl: ECGSource {
    func startRecording(duration: Duration) async throws
}

nonisolated struct DeviceStatus: Equatable, Sendable {
    var isConnected = false
    var electrodeContact: [Electrode: Bool]?
    var heartbeatDetected: Bool?
    var isRecording = false
    var movementDetected = false
}

nonisolated struct SourceCapabilities: Equatable, Sendable {
    var reportsStatus: Bool
    var controlsRecording: Bool
}

extension ECGSource {
    var capabilities: SourceCapabilities {
        SourceCapabilities(
            reportsStatus: self is any ECGStatusReporting,
            controlsRecording: self is any ECGRecordingControl
        )
    }
}

nonisolated enum ECGSourceError: LocalizedError {
    case healthUnavailable
    case deviceNotFound
    case noFileChosen
    case unreadableFile(String)

    var errorDescription: String? {
        switch self {
        case .healthUnavailable: String(localized: "Health isn't available on this device.")
        case .deviceNotFound: String(localized: "The device wasn't found.")
        case .noFileChosen: String(localized: "No file chosen. Pick one in the facilitator panel.")
        case .unreadableFile(let reason): reason
        }
    }
}

/// Where a device's recordings come from. Picked per device in the facilitator panel.
enum SourceMode: String, CaseIterable, Identifiable {
    case real
    case simulated
    case file

    var id: Self { self }

    func title(for device: RecordingDevice) -> String {
        switch self {
        case .real: device == .appleWatch ? String(localized: "Health") : String(localized: "Real")
        case .simulated: String(localized: "Simulated")
        case .file: String(localized: "From file")
        }
    }

    /// The vest has no real adapter yet.
    static func available(for device: RecordingDevice) -> [SourceMode] {
        switch device {
        case .vest: [.simulated, .file]
        case .appleWatch: [.real, .simulated, .file]
        }
    }

    /// Health has no Apple Watch ECGs on the Simulator.
    static func platformDefault(for device: RecordingDevice) -> SourceMode {
        switch device {
        case .vest:
            return .simulated
        case .appleWatch:
            #if targetEnvironment(simulator)
            return .simulated
            #else
            return .real
            #endif
        }
    }
}

/// What the simulators read from the facilitator panel. Read on every call, so a scenario that
/// has played out takes effect at once.
nonisolated struct SimulationSettings: Sendable {
    var scenario: DemoScenario = .normal
    var looseElectrode: Electrode = .la
    /// The child's heart rate on a normal day.
    var restingHeartRate: Double = 104
    /// Pause between simulated steps.
    var stepDelay: Duration = .seconds(1)
}

nonisolated extension Duration {
    var inSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
```

- [ ] **Step 5: Write the simulated vest**

Create `ECG/Signal/SimulatedVestSource.swift`:

```swift
import Foundation

/// The vest, simulated for the facilitator's scenario. It behaves like the most capable vest we
/// might get: it reports its status, lets the app start a recording, and returns leads I, II and V1.
final class SimulatedVestSource: ECGStatusReporting, ECGRecordingControl {
    let device = RecordingDevice.vest
    let reportsHeartbeat = true

    /// Recordings are at least this long, so the demo's short countdown still gives enough beats.
    nonisolated static let shortestRecording: Double = 30

    private let settings: () -> SimulationSettings
    /// Set by `startRecording`: the next status stream plays the recording instead of the check.
    private var pendingRecording = false
    private var requestedSeconds = 0.0
    private var recordedSeconds = SimulatedVestSource.shortestRecording

    init(settings: @escaping () -> SimulationSettings) {
        self.settings = settings
    }

    func prepare() async throws {}

    func startRecording(duration: Duration) async throws {
        requestedSeconds = duration.inSeconds
        recordedSeconds = max(duration.inSeconds, Self.shortestRecording)
        pendingRecording = true
    }

    func statusUpdates() -> AsyncStream<DeviceStatus> {
        let settings = settings()
        let steps: [(delay: Duration, status: DeviceStatus)]
        if pendingRecording {
            pendingRecording = false
            var previous = 0.0
            steps = Self.recordingTimeline(for: settings.scenario, looseElectrode: settings.looseElectrode).map { event in
                let delay = Duration.seconds(requestedSeconds * (event.fraction - previous))
                previous = event.fraction
                return (delay: delay, status: event.status)
            }
        } else {
            steps = Self.checkTimeline(for: settings.scenario, looseElectrode: settings.looseElectrode).map { step in
                (delay: settings.stepDelay * step.delay, status: step.status)
            }
        }
        let (stream, continuation) = AsyncStream.makeStream(of: DeviceStatus.self)
        let task = Task {
            for step in steps {
                try? await Task.sleep(for: step.delay)
                if Task.isCancelled { break }
                continuation.yield(step.status)
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        let settings = settings()
        try await Task.sleep(for: settings.stepDelay)
        return Self.recording(
            for: settings.scenario,
            looseElectrode: settings.looseElectrode,
            restingHeartRate: settings.restingHeartRate,
            seconds: recordedSeconds,
            endingAt: .now
        )
    }

    /// What the live check sees, one update at a time. `delay` is in multiples of the step delay.
    nonisolated static func checkTimeline(for scenario: DemoScenario, looseElectrode: Electrode) -> [(delay: Double, status: DeviceStatus)] {
        guard scenario != .noSignal else {
            return [(delay: 1, status: DeviceStatus(isConnected: false))]
        }
        var status = DeviceStatus(isConnected: true)
        var timeline: [(delay: Double, status: DeviceStatus)] = [(delay: 1, status: status)]
        status.heartbeatDetected = scenario != .childMoving
        timeline.append((delay: 1, status: status))
        guard scenario != .childMoving else { return timeline }
        // Electrodes report in one by one, in number order.
        var contact: [Electrode: Bool] = [:]
        for electrode in Electrode.allCases.sorted(by: { $0.number < $1.number }) {
            contact[electrode] = !(scenario == .looseElectrode && electrode == looseElectrode)
            status.electrodeContact = contact
            timeline.append((delay: 1.0 / 3, status: status))
        }
        return timeline
    }

    /// What happens during a recording, at fractions of its length.
    nonisolated static func recordingTimeline(for scenario: DemoScenario, looseElectrode: Electrode) -> [(fraction: Double, status: DeviceStatus)] {
        let recording = DeviceStatus(
            isConnected: true,
            electrodeContact: Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, true) }),
            heartbeatDetected: true,
            isRecording: true
        )
        switch scenario {
        case .movementDuringRecording:
            var moving = recording
            moving.movementDetected = true
            return [(fraction: 0, status: recording), (fraction: 0.4, status: moving), (fraction: 0.5, status: recording)]
        case .signalLostDuringRecording:
            var lost = recording
            lost.isRecording = false
            lost.electrodeContact?[looseElectrode] = false
            return [(fraction: 0, status: recording), (fraction: 0.4, status: lost)]
        default:
            return [(fraction: 0, status: recording)]
        }
    }

    /// The synthetic recording the vest returns for a scenario. Nil when the vest isn't found.
    nonisolated static func recording(
        for scenario: DemoScenario,
        looseElectrode: Electrode,
        restingHeartRate: Double,
        seconds: Double = shortestRecording,
        endingAt end: Date
    ) -> ECGRecording? {
        var heartRate = restingHeartRate - 2
        var irregular = false
        var noise = 0.01
        var loose: Set<Electrode> = []
        switch scenario {
        case .noSignal:
            return nil
        case .normal, .movementDuringRecording, .signalLostDuringRecording:
            break
        case .childMoving:
            noise = SyntheticECGSignal.looseElectrodeNoise
        case .looseElectrode:
            loose = [looseElectrode]
        case .abnormal:
            heartRate = 150
            irregular = true
        case .unsure:
            heartRate = restingHeartRate * 1.17
        }
        return ECGRecording(
            device: .vest,
            deviceModel: String(localized: "Simulated vest"),
            startDate: end.addingTimeInterval(-seconds),
            channels: SyntheticECGSignal.vestChannels(
                heartRate: heartRate,
                seconds: seconds,
                irregular: irregular,
                noise: noise,
                looseElectrodes: loose
            )
        )
    }
}
```

- [ ] **Step 6: Write the file source and samples**

Create `ECG/Signal/FileECGSource.swift`:

```swift
import Foundation

/// A recording read from a file, standing in for a device.
nonisolated struct LoadedRecording: Sendable {
    var name: String
    var recording: ECGRecording
}

nonisolated extension LoadedRecording {
    /// Reads a CSV file. Files picked in the Files app need security-scoped access.
    static func read(from url: URL, device: RecordingDevice) throws -> LoadedRecording {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        let text = try String(contentsOf: url, encoding: .utf8)
        let name = url.lastPathComponent
        return LoadedRecording(name: name, recording: try ECGCSVParser.parse(text, name: name, device: device))
    }
}

/// Plays back a file as if the device had just sent it. No status and no recording control,
/// so it shows the path for a device that only delivers finished recordings.
final class FileECGSource: ECGSource {
    let device: RecordingDevice
    private let file: LoadedRecording?

    init(device: RecordingDevice, file: LoadedRecording?) {
        self.device = device
        self.file = file
    }

    func prepare() async throws {
        guard file != nil else { throw ECGSourceError.noFileChosen }
    }

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        guard var recording = file?.recording else { return nil }
        recording.id = UUID()
        recording.device = device
        recording.startDate = .now
        return recording
    }
}

/// Recordings bundled with the app, so a file can be tried without the Files app.
nonisolated enum SampleRecording: String, CaseIterable, Identifiable, Sendable {
    case normal = "sample-normal"
    case looseElectrode = "sample-loose"
    case irregular = "sample-irregular"

    var id: Self { self }

    var title: String {
        switch self {
        case .normal: String(localized: "Sample: normal rhythm")
        case .looseElectrode: String(localized: "Sample: electrode 2 loose")
        case .irregular: String(localized: "Sample: fast, irregular rhythm")
        }
    }

    func load(as device: RecordingDevice, bundle: Bundle = .main) throws -> LoadedRecording {
        guard let url = bundle.url(forResource: rawValue, withExtension: "csv") else {
            throw ECGSourceError.unreadableFile(String(localized: "\(rawValue).csv isn't in the app."))
        }
        return try LoadedRecording.read(from: url, device: device)
    }
}
```

- [ ] **Step 7: Run the tests**

Run with:
- `-only-testing:ECGTests/SimulatedVestTimelineTests`
- `-only-testing:ECGTests/SimulatedVestScenarioTests`
- `-only-testing:ECGTests/ECGSourceTests`
- `-only-testing:ECGTests/SampleRecordingTests`

Expected: all pass.

If `everySampleLoads` fails with "isn't in the app":
1. Check that the CSVs were copied into the app with `ls build/DerivedData/Build/Products/Debug-iphonesimulator/ECG.app/*.csv`.
2. If they weren't, open the project in Xcode and confirm `ECG/Samples` shows under the ECG target's synchronized folder.

- [ ] **Step 8: Commit**

```bash
git add ECG/Signal/ECGSource.swift ECG/Signal/SimulatedVestSource.swift ECG/Signal/FileECGSource.swift ECG/Samples scripts/make_sample_recordings.py ECGTests/ECGSourceTests.swift
git commit -m "Add ECG sources: the simulated vest, CSV files and bundled samples"
```

---

### Task 7: Apple Watch and the store on `ECGSource`; one check screen for every device

**Files:**
- Rename and rewrite: `ECG/Signal/WatchRecordingSource.swift` → `ECG/Signal/SimulatedWatchSource.swift`
- Rename and rewrite: `ECG/Signal/HealthKitWatchSource.swift` → `ECG/Signal/HealthKitECGSource.swift`
- Delete: `ECG/Signal/WatchRecording.swift`
- Rename and rewrite: `ECG/Features/Recording/WatchCheckView.swift` → `ECG/Features/Recording/RecordingCheckView.swift`
- Modify:
  - `ECG/Model/Models.swift`: `Baseline`, `RecordingEntry`, `PendingResult` moves in, `SignalLayer`, `CheckStage`; delete `Electrode.demoAmplitude`
  - `ECG/Model/DemoData.swift`: drop `PendingResult`, add `restingHeartRate`
  - `ECG/Model/DemoStore.swift`
  - `ECG/Features/Recording/RecordingFlow.swift`, `GetReadyView.swift`, `VestCheckView.swift`, `SignalCheckRows.swift`
  - `ECG/Features/Doctor/BaselineView.swift`, `ECG/Features/Doctor/DoctorHistoryView.swift`
  - `ECG/Features/Facilitator/FacilitatorPanel.swift`
  - `ECGTests/ECGTests.swift` (remove the old watch tests and helper)
  - `ECGUITests/ECGUITests.swift` (`watch.continue` → `check.continue`)
- Test: `ECGTests/AppleWatchSourceTests.swift`

**Interfaces:**
- **Consumes:** Tasks 1–6.
- **Produces:**
  - `SimulatedWatchSource(settings:)` and `SimulatedWatchSource.recording(for:restingHeartRate:endingAt:) -> ECGRecording?`
  - `HealthKitECGSource()`
  - `DemoStore`:
    - properties `sourceModes: [RecordingDevice: SourceMode]`, `loadedFiles: [RecordingDevice: LoadedRecording]`, `analyzer: any RecordingAnalyzer`, `simulationSettings`, `fetchTimeout`
    - `makeSource(for:) -> any ECGSource`
  - `DemoData.restingHeartRate`
  - `PendingResult(device:status:heartRate:reasons:duration:recording:analyzerVersion:)` and `PendingResult(recording:analysis:analyzerVersion:)`
  - `RecordingEntry.recording`, `RecordingEntry.analyzerVersion`
  - `CheckStage` (`.live .recording`), `SignalLayer.title(for:stage:)`, `SignalLayer.problem(for:stage:childName:electrodes:)`
  - `RecordingFlow.device`, `RecordingFlow.source`, `RecordingFlow.searchStart`, step `.check`
  - `RecordingCheckView`, whose Continue button is `check.continue` and whose retry button is `signal.checkAgain`

- [ ] **Step 1: Write the failing test**

Create `ECGTests/AppleWatchSourceTests.swift`:

```swift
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
        #expect(store.makeSource(for: .vest) is SimulatedVestSource)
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run with `-only-testing:ECGTests/SourceModeTests`. Expected: the build fails because `SimulatedWatchSource(settings:)`, `sourceModes` and `problem(for:stage:childName:electrodes:)` don't exist.

- [ ] **Step 3: Update the model**

In `ECG/Model/Models.swift`:

**(a)** Replace the `Baseline` struct with:

```swift
nonisolated struct Baseline {
    var recordedAt: Date
    var heartRate: Int
    var source: String
    var device: RecordingDevice
    /// The clinic recording itself. The first-visit placeholder has none.
    var recording: ECGRecording?
}
```

**(b)** In `RecordingEntry`, replace

```swift
    var device: RecordingDevice
    /// Real trace for Apple Watch recordings. Vest recordings are simulated and have none.
    var waveform: Waveform?
```

with

```swift
    var device: RecordingDevice
    /// The checked recording. Entries made for tests have none.
    var recording: ECGRecording?
    /// Which analysis produced the status, for example "Prototype rules 0.2".
    var analyzerVersion: String?
```

**(c)** Directly after `RecordingEntry`, add:

```swift
/// A finished, checked recording, before the parent's notes.
nonisolated struct PendingResult {
    var device: RecordingDevice
    var status: RecordingStatus
    var heartRate: Int
    var reasons: [String]
    var duration: TimeInterval
    var recording: ECGRecording?
    var analyzerVersion: String?

    init(
        device: RecordingDevice,
        status: RecordingStatus,
        heartRate: Int,
        reasons: [String],
        duration: TimeInterval,
        recording: ECGRecording?,
        analyzerVersion: String?
    ) {
        self.device = device
        self.status = status
        self.heartRate = heartRate
        self.reasons = reasons
        self.duration = duration
        self.recording = recording
        self.analyzerVersion = analyzerVersion
    }

    init(recording: ECGRecording, analysis: AnalysisResult, analyzerVersion: String) {
        self.init(
            device: recording.device,
            status: analysis.status,
            heartRate: analysis.heartRate,
            reasons: analysis.reasons,
            duration: recording.duration,
            recording: recording,
            analyzerVersion: analyzerVersion
        )
    }

    func entry(date: Date, notes: String, symptoms: Set<Symptom>) -> RecordingEntry {
        RecordingEntry(
            date: date,
            duration: duration,
            status: status,
            heartRate: heartRate,
            reasons: reasons,
            notes: notes,
            symptoms: symptoms,
            device: device,
            recording: recording,
            analyzerVersion: analyzerVersion
        )
    }
}
```

**(d)** Delete the `demoAmplitude` property from `Electrode`, together with its doc comment.

**(e)** Replace the whole `SignalLayer` enum (keep `SignalProblem` as it is) with:

```swift
/// When the signal check runs: live before recording, or on the finished recording.
nonisolated enum CheckStage {
    case live
    case recording
}

/// The PRD's three-layer signal check, worded for each device.
nonisolated enum SignalLayer: CaseIterable, Identifiable {
    case received
    case looksLikeECG
    case electrodes

    var id: Self { self }

    func title(for device: RecordingDevice, stage: CheckStage = .live) -> String {
        switch (self, device) {
        case (.received, .vest): stage == .live ? String(localized: "Vest connected") : String(localized: "Recording received")
        case (.received, .appleWatch): String(localized: "Recording found")
        case (.looksLikeECG, .vest): String(localized: "Heartbeat signal")
        case (.looksLikeECG, .appleWatch): String(localized: "Heartbeat found")
        case (.electrodes, .vest): String(localized: "All 5 electrodes touching the skin")
        case (.electrodes, .appleWatch): String(localized: "Clear enough to read")
        }
    }

    /// What went wrong and how to fix it. `electrodes` are the ones found off the skin.
    func problem(for device: RecordingDevice, stage: CheckStage = .live, childName: String, electrodes: [Electrode]) -> SignalProblem {
        switch (self, device) {
        case (.received, .vest):
            if stage == .live {
                return SignalProblem(
                    reason: String(localized: "We can't find the vest."),
                    fix: String(localized: "Switch the vest on and keep the phone close by.")
                )
            }
            return SignalProblem(
                reason: String(localized: "We haven't received the recording from the vest yet."),
                fix: String(localized: "Make sure the vest finished recording, is switched on and close to the phone. Then check again.")
            )
        case (.looksLikeECG, .vest):
            return SignalProblem(
                reason: String(localized: "We can't see a clear heartbeat yet."),
                fix: String(localized: "Help \(childName) stay still and calm for a moment.")
            )
        case (.electrodes, .vest):
            return Self.electrodeProblem(electrodes, childName: childName)
        case (.received, .appleWatch):
            return SignalProblem(
                reason: String(localized: "We haven't received the recording yet."),
                fix: String(localized: "Make sure the watch finished the 30-second recording. Keep this phone unlocked and near the watch, then check again. If it never arrives, allow ECG access in Settings › Health › Data Access & Devices.")
            )
        case (.looksLikeECG, .appleWatch), (.electrodes, .appleWatch):
            return SignalProblem(
                reason: String(localized: "The recording isn't clear enough to read."),
                fix: String(localized: "Take it again on the watch: rest \(childName)'s arms, fasten the band snugly, keep the wrist dry and move away from plugged-in electronics. Then tap Check again.")
            )
        }
    }

    private static func electrodeProblem(_ electrodes: [Electrode], childName: String) -> SignalProblem {
        guard let first = electrodes.first else {
            return SignalProblem(
                reason: String(localized: "The recording isn't clear enough to read."),
                fix: String(localized: "Check that all 5 electrodes touch the skin, help \(childName) keep still, then record again.")
            )
        }
        guard electrodes.count > 1 else {
            return SignalProblem(
                reason: String(localized: "Electrode \(first.number), on the \(first.parentLocation), isn't touching the skin."),
                fix: String(localized: "Press electrode \(first.number) gently against the skin, or fasten the vest a little tighter.")
            )
        }
        let numbers = electrodes.map { String($0.number) }.formatted(.list(type: .and))
        return SignalProblem(
            reason: String(localized: "Electrodes \(numbers) aren't touching the skin."),
            fix: String(localized: "Press each of them gently against the skin, or fasten the vest a little tighter.")
        )
    }
}
```

**(f)** In `ECG/Model/DemoData.swift`:
1. Delete the `PendingResult` struct; it now lives in `Models.swift`.
2. Add `static let restingHeartRate = 104` under `static let doctorPIN = "1234"`.
3. In `baseline`, replace `heartRate: 104,` with `heartRate: restingHeartRate,`.
4. In `vestResult`, replace the final `return PendingResult(device: .vest, status: status, heartRate: heartRate, reasons: reasons, duration: duration, waveform: nil)` with:

```swift
        return PendingResult(device: .vest, status: status, heartRate: heartRate, reasons: reasons, duration: duration, recording: nil, analyzerVersion: nil)
```

- [ ] **Step 4: Replace the Apple Watch sources**

Run `git mv ECG/Signal/WatchRecordingSource.swift ECG/Signal/SimulatedWatchSource.swift && git mv ECG/Signal/HealthKitWatchSource.swift ECG/Signal/HealthKitECGSource.swift && git rm -q ECG/Signal/WatchRecording.swift`.

Write `ECG/Signal/SimulatedWatchSource.swift`:

```swift
import Foundation

/// Fakes an Apple Watch ECG for the facilitator's scenario, so the real checks run on the Simulator too.
final class SimulatedWatchSource: ECGSource {
    let device = RecordingDevice.appleWatch
    private let settings: () -> SimulationSettings

    init(settings: @escaping () -> SimulationSettings) {
        self.settings = settings
    }

    func prepare() async throws {}

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        let settings = settings()
        try await Task.sleep(for: settings.stepDelay * 2)
        return Self.recording(for: settings.scenario, restingHeartRate: settings.restingHeartRate, endingAt: .now)
    }

    nonisolated static func recording(for scenario: DemoScenario, restingHeartRate: Double, endingAt end: Date) -> ECGRecording? {
        let heartRate: Double
        var rhythm = DeviceRhythm.sinusRhythm
        var irregular = false
        var noise = 0.01
        var heartbeat = true

        switch scenario {
        case .noSignal:
            return nil
        case .normal:
            heartRate = restingHeartRate - 2
        case .childMoving:
            heartRate = restingHeartRate
            heartbeat = false
            noise = 0.4
            rhythm = .inconclusivePoorReading
        case .looseElectrode, .movementDuringRecording, .signalLostDuringRecording:
            heartRate = restingHeartRate
            noise = 0.05
            rhythm = .inconclusivePoorReading
        case .abnormal:
            heartRate = 150
            irregular = true
            rhythm = .atrialFibrillation
        case .unsure:
            heartRate = restingHeartRate * 1.17
        }

        let sampleRate = 512.0
        let seconds = 30.0
        let samples = SyntheticECGSignal.samples(
            heartRate: heartRate,
            seconds: seconds,
            sampleRate: sampleRate,
            irregular: irregular,
            noise: noise,
            heartbeat: heartbeat
        )
        return ECGRecording(
            device: .appleWatch,
            deviceModel: String(localized: "Simulated Apple Watch"),
            startDate: end.addingTimeInterval(-seconds),
            channels: [ECGChannel(lead: .i, waveform: Waveform(samples: samples, sampleRate: sampleRate))],
            deviceInterpretation: DeviceInterpretation(rhythm: rhythm, heartRate: heartbeat ? heartRate : nil)
        )
    }
}
```

Write `ECG/Signal/HealthKitECGSource.swift`:

```swift
import Foundation
import HealthKit

/// Reads Apple Watch ECGs from the Health app. The watch records; Health syncs it to the iPhone.
/// Read-only: the app never writes to Health.
final class HealthKitECGSource: ECGSource {
    let device = RecordingDevice.appleWatch
    private let store = HKHealthStore()

    func prepare() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw ECGSourceError.healthUnavailable }
        try await store.requestAuthorization(toShare: [], read: [HKObjectType.electrocardiogramType()])
    }

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        try await withThrowingTaskGroup(of: ECGRecording?.self) { group in
            group.addTask { try await self.waitForRecording(after: date) }
            group.addTask {
                try await Task.sleep(for: timeout)
                return nil
            }
            let first = try await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Watches Health live, so a recording is picked up as soon as the watch syncs it.
    private func waitForRecording(after date: Date) async throws -> ECGRecording? {
        let predicate = HKQuery.predicateForSamples(withStart: date, end: nil, options: .strictStartDate)
        let query = HKAnchoredObjectQueryDescriptor(predicates: [.electrocardiogram(predicate)], anchor: nil)
        for try await update in query.results(for: store) {
            if let latest = update.addedSamples.max(by: { $0.startDate < $1.startDate }) {
                return try await makeRecording(from: latest)
            }
        }
        return nil
    }

    private func makeRecording(from ecg: HKElectrocardiogram) async throws -> ECGRecording {
        var samples: [Float] = []
        samples.reserveCapacity(ecg.numberOfVoltageMeasurements)
        for try await measurement in HKElectrocardiogramQueryDescriptor(ecg).results(for: store) {
            if let quantity = measurement.quantity(for: .appleWatchSimilarToLeadI) {
                samples.append(Float(quantity.doubleValue(for: .volt()) * 1000))
            }
        }
        let beatsPerMinute = HKUnit.count().unitDivided(by: .minute())
        let model = [ecg.device?.name, ecg.device?.hardwareVersion].compactMap { $0 }.joined(separator: " · ")
        return ECGRecording(
            id: ecg.uuid,
            device: .appleWatch,
            deviceModel: model.isEmpty ? "Apple Watch" : model,
            startDate: ecg.startDate,
            channels: [ECGChannel(
                lead: .i,
                waveform: Waveform(samples: samples, sampleRate: ecg.samplingFrequency?.doubleValue(for: .hertz()) ?? 512)
            )],
            deviceInterpretation: DeviceInterpretation(
                rhythm: DeviceRhythm(ecg.classification),
                heartRate: ecg.averageHeartRate?.doubleValue(for: beatsPerMinute)
            )
        )
    }
}

private extension DeviceRhythm {
    init(_ classification: HKElectrocardiogram.Classification) {
        switch classification {
        case .sinusRhythm: self = .sinusRhythm
        case .atrialFibrillation: self = .atrialFibrillation
        case .inconclusiveLowHeartRate: self = .inconclusiveLowHeartRate
        case .inconclusiveHighHeartRate: self = .inconclusiveHighHeartRate
        case .inconclusivePoorReading: self = .inconclusivePoorReading
        case .inconclusiveOther, .unrecognized: self = .inconclusiveOther
        case .notSet: self = .notSet
        @unknown default: self = .inconclusiveOther
        }
    }
}
```

- [ ] **Step 5: Let the store make sources**

In `ECG/Model/DemoStore.swift`:

**(a)** Replace `var watchDataMode = WatchDataMode.platformDefault` with:

```swift
    /// Where each device's recordings come from.
    var sourceModes: [RecordingDevice: SourceMode] = Dictionary(
        uniqueKeysWithValues: RecordingDevice.allCases.map { ($0, SourceMode.platformDefault(for: $0)) }
    )
    /// Files picked in the facilitator panel, per device.
    var loadedFiles: [RecordingDevice: LoadedRecording] = [:]
```

**(b)** Replace `@ObservationIgnored private let healthKitSource = HealthKitWatchSource()` with:

```swift
    /// Turns checked recordings into results. The ML model will take its place.
    @ObservationIgnored let analyzer: any RecordingAnalyzer = RuleBasedAnalyzer()
    @ObservationIgnored private let healthKitSource = HealthKitECGSource()
```

**(c)** In `makeForLaunch`, replace `store.watchDataMode = .simulated` with `store.sourceModes[.appleWatch] = .simulated`.

**(d)** Replace the `watchTimeout` property and the whole `makeWatchSource()` function with:

```swift
    /// How long to wait for a device to deliver a finished recording.
    var fetchTimeout: Duration { .seconds(90) }

    /// What the simulators read, at the moment they read it.
    var simulationSettings: SimulationSettings {
        SimulationSettings(
            scenario: scenario,
            looseElectrode: looseElectrode,
            restingHeartRate: Double(baseline.heartRate > 0 ? baseline.heartRate : DemoData.restingHeartRate),
            stepDelay: stepDelay
        )
    }

    func makeSource(for device: RecordingDevice) -> any ECGSource {
        let settings: () -> SimulationSettings = { [weak self] in self?.simulationSettings ?? SimulationSettings() }
        switch (device, sourceModes[device] ?? .simulated) {
        case (.appleWatch, .real):
            return healthKitSource
        case (.appleWatch, .simulated):
            return SimulatedWatchSource(settings: settings)
        case (.vest, .real), (.vest, .simulated):
            // No real vest adapter yet.
            return SimulatedVestSource(settings: settings)
        case (_, .file):
            return FileECGSource(device: device, file: loadedFiles[device])
        }
    }
```

- [ ] **Step 6: One check screen**

In `ECG/Features/Recording/SignalCheckRows.swift`:
1. Add two properties to `SignalCheckRows` between `let device: RecordingDevice` and `let states`:

   ```swift
       var stage: CheckStage = .live
       var layers: [SignalLayer] = SignalLayer.allCases
   ```

2. In `body`, replace both `SignalLayer.allCases` with `layers`.
3. In `row(_:)`, replace both `layer.title(for: device)` with `layer.title(for: device, stage: stage)`.

In `ECG/Features/Recording/VestCheckView.swift`, replace `sensor: store.looseElectrode` with `electrodes: [store.looseElectrode]`.

In `ECG/Features/Recording/RecordingFlow.swift`:
1. Rename the step `case watchCheck` to `case check`.
2. Replace

   ```swift
       /// Only Apple Watch ECGs that start after this belong to this attempt.
       var watchSearchStart = Date.now
   ```

   with

   ```swift
       /// Only recordings that start after this belong to this attempt.
       var searchStart = Date.now
       /// The device this attempt uses. Set when the parent continues from Get ready.
       var device = RecordingDevice.vest
       /// Where this attempt's recording comes from.
       @ObservationIgnored var source: (any ECGSource)?
   ```

3. In `RecordingFlowView`, change the watch guide's `flow.path.append(.watchCheck)` to `flow.path.append(.check)`, and `case .watchCheck: WatchCheckView()` to `case .check: RecordingCheckView()`.

In `ECG/Features/Recording/GetReadyView.swift`, replace `start()` and `openGuide()` with:

```swift
    private func start() {
        if isGuided {
            openGuide()
        } else {
            prepareAttempt()
            flow.path.append(device == .vest ? .vestCheck : .check)
        }
    }

    private func openGuide() {
        prepareAttempt()
        flow.path.append(device == .vest ? .vestGuide : .watchGuide)
    }

    /// Picks the device and its source. The search start stays at the flow's start, because parents
    /// often record on the watch before tapping Get recording.
    private func prepareAttempt() {
        flow.device = device
        flow.source = store.makeSource(for: device)
    }
```

Run `git mv ECG/Features/Recording/WatchCheckView.swift ECG/Features/Recording/RecordingCheckView.swift` and write:

```swift
import SwiftUI

/// Gets the finished recording from the device or file, checks it, then analyses it.
/// Every recording path ends here: Apple Watch, files, and the vest after its countdown.
struct RecordingCheckView: View {
    @Environment(DemoStore.self) private var store
    @Environment(RecordingFlow.self) private var flow

    @State private var states: [SignalLayer: CheckRowState] = [:]
    @State private var report: QualityReport?
    @State private var failedLayer: SignalLayer?
    @State private var isReady = false
    @State private var pendingResult: PendingResult?
    @State private var run = 0

    private var device: RecordingDevice { flow.device }
    private var controlsRecording: Bool { flow.source?.capabilities.controlsRecording ?? false }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("We get the recording from the \(device.title) and check it, so the result can be trusted.")
                    .font(.title3)
                SignalCheckRows(device: device, stage: .recording, states: states, waitingNote: waitingNote)
                if let failedLayer {
                    SignalProblemCard(problem: failedLayer.problem(
                        for: device,
                        stage: .recording,
                        childName: store.child.firstName,
                        electrodes: report?.looseElectrodes ?? []
                    )) {
                        if let report, !report.looseElectrodes.isEmpty {
                            SensorDiagram(states: diagramStates(report), childName: store.child.firstName)
                        }
                    }
                } else if isReady {
                    readyCard
                }
            }
            .padding()
        }
        .screenBackground()
        .actionBar {
            if failedLayer != nil {
                // The vest needs a new recording; the watch may simply not have synced yet.
                CheckAgainButton(title: device == .vest ? "Record again" : "Check again", action: tryAgain)
            } else if isReady {
                Button(action: finish) {
                    Text("Continue").frame(maxWidth: .infinity)
                }
                .wideProminentButton()
                .accessibilityIdentifier("check.continue")
            }
        }
        .navigationTitle("Checking the ECG")
        .flowToolbar()
        .task(id: run) { await runCheck() }
    }

    private var waitingNote: LocalizedStringKey {
        switch (device, controlsRecording) {
        case (.appleWatch, _): "Waiting for the watch. This can take up to a minute."
        case (.vest, true): "Getting the recording from the vest…"
        case (.vest, false): "Start the recording on the vest. We'll fetch it when it's done."
        }
    }

    private var readyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Recording received", systemImage: "checkmark.seal.fill")
                .font(.headline)
                .foregroundStyle(.green)
            device == .vest ? Text("You can take the vest off now.") : Text("You can take the watch off now.")
        }
        .card()
    }

    private func diagramStates(_ report: QualityReport) -> [Electrode: CheckRowState] {
        Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, report.looseElectrodes.contains($0) ? .failed : .passed) })
    }

    private func tryAgain() {
        store.consumeScenario()
        if controlsRecording {
            // The app starts recordings on this device: record again.
            flow.path.removeLast()
            flow.path.append(.record)
        } else {
            run += 1
        }
    }

    private func finish() {
        if let pendingResult {
            flow.finish(with: pendingResult, store: store)
        }
    }

    private func runCheck() async {
        failedLayer = nil
        isReady = false
        report = nil
        for layer in SignalLayer.allCases {
            states[layer] = .waiting
        }
        states[.received] = .checking

        guard let source = flow.source else { return }
        let recording: ECGRecording?
        do {
            try await source.prepare()
            recording = try await source.nextRecording(after: flow.searchStart, timeout: store.fetchTimeout)
        } catch {
            if Task.isCancelled { return }
            recording = nil
        }
        if Task.isCancelled { return }
        guard let recording else {
            fail(.received)
            return
        }
        states[.received] = .passed

        let quality = RecordingQualityCheck.evaluate(recording)
        for layer in [SignalLayer.looksLikeECG, .electrodes] {
            states[layer] = .checking
            try? await Task.sleep(for: store.stepDelay)
            if Task.isCancelled { return }
            if quality.failedLayer == layer {
                // Only a newer recording counts for the next try.
                flow.searchStart = recording.endDate
                report = quality
                fail(layer)
                return
            }
            states[layer] = .passed
        }

        let analyzer = store.analyzer
        let analysis = await analyzer.analyze(recording, quality: quality, baseline: store.baseline)
        if Task.isCancelled { return }
        pendingResult = PendingResult(recording: recording, analysis: analysis, analyzerVersion: analyzer.version)
        store.consumeScenario()
        if controlsRecording {
            // The parent already waited through the countdown: straight to the result.
            finish()
        } else {
            withAnimation { isReady = true }
        }
    }

    private func fail(_ layer: SignalLayer) {
        states[layer] = .failed
        withAnimation { failedLayer = layer }
    }
}
```

- [ ] **Step 7: The baseline recorder uses sources for both devices**

Replace the whole of `ECG/Features/Doctor/BaselineView.swift` with:

```swift
import SwiftUI

struct BaselineView: View {
    @Environment(DemoStore.self) private var store
    @State private var showNewBaseline = false

    var body: some View {
        List {
            Section("Current baseline") {
                LabeledContent("Recorded", value: store.baseline.recordedAt.formatted(date: .abbreviated, time: .omitted))
                LabeledContent("Where", value: store.baseline.source)
                LabeledContent("Device", value: store.baseline.recording?.deviceModel ?? store.baseline.device.title)
                LabeledContent("Heart rate", value: String(localized: "\(store.baseline.heartRate) bpm"))
            }
            if let channel = store.baseline.recording?.primaryChannel {
                Section("Waveform · lead \(channel.lead.rawValue) (\(store.baseline.device.title))") {
                    ECGStrip(waveform: channel.waveform)
                        .listRowInsets(EdgeInsets())
                }
            } else {
                Section("Waveform (demo)") {
                    ECGStrip(heartRate: store.baseline.heartRate)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                Button("Record new baseline", systemImage: "waveform.path.ecg") { showNewBaseline = true }
            } footer: {
                Text("Children's ECGs change as they grow. Keep or replace the baseline at each visit so home recordings are compared with an up-to-date reference. To test with Apple Watch, record a Watch baseline first.")
            }
        }
        .navigationTitle("Baseline ECG")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showNewBaseline) {
            NavigationStack {
                BaselineRecorderView(useTitle: "Replace baseline", keepTitle: "Keep current baseline") { newBaseline in
                    if let newBaseline { store.baseline = newBaseline }
                    showNewBaseline = false
                }
                .navigationTitle("New baseline")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { showNewBaseline = false }
                    }
                }
            }
        }
    }
}

/// Records a baseline with any device's source, checks it, and lets the doctor keep it.
/// Calls `onFinish` with the new baseline, or nil when the doctor keeps the current one.
struct BaselineRecorderView: View {
    @Environment(DemoStore.self) private var store
    let useTitle: LocalizedStringKey
    var keepTitle: LocalizedStringKey?
    let onFinish: (Baseline?) -> Void

    private enum Phase {
        case ready
        case recording
        case waiting
        case problem(String)
        case review(Baseline)
    }

    @State private var phase = Phase.ready
    @State private var device = RecordingDevice.vest
    @State private var progress = 0.0
    @State private var searchStart = Date.now
    @State private var source: (any ECGSource)?
    private let vestDemoSeconds = 5

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                switch phase {
                case .ready:
                    ready
                case .recording:
                    recording
                case .waiting:
                    waiting
                case .problem(let message):
                    problem(message)
                case .review(let candidate):
                    review(candidate)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .actionBar { actions }
        .onAppear { searchStart = .now }
    }

    @ViewBuilder
    private var actions: some View {
        switch phase {
        case .ready:
            Button(action: start) {
                (device == .vest ? Text("Start") : Text("Get recording")).frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("baseline.start")
        case .problem:
            Button(action: start) {
                Text("Check again").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
        case .review(let candidate):
            Button {
                onFinish(candidate)
            } label: {
                Text(useTitle).frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("baseline.use")
            if let keepTitle {
                Button {
                    onFinish(nil)
                } label: {
                    Text(keepTitle).frame(maxWidth: .infinity)
                }
                .wideButton()
            }
        case .recording, .waiting:
            EmptyView()
        }
    }

    private var ready: some View {
        VStack(spacing: 20) {
            Picker("Device", selection: $device) {
                ForEach(RecordingDevice.allCases) { device in
                    Text(device.title).tag(device)
                }
            }
            .pickerStyle(.segmented)
            Image(systemName: device == .vest ? "waveform.path.ecg.rectangle" : "applewatch")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
                .padding(.top, 12)
            switch device {
            case .vest:
                Text("Fit the vest, make sure the child is lying calm and still, then record for 60 seconds.")
                Text("Demo: records for \(vestDemoSeconds) seconds.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            case .appleWatch:
                Text("Take a 30-second ECG with the ECG app on the watch: band snug, arms resting, a finger from the other hand on the Digital Crown. Then tap Get recording.")
            }
        }
        .multilineTextAlignment(.center)
    }

    private var recording: some View {
        ProgressView(value: progress) {
            Text("Recording baseline…")
        }
        .padding(.top, 40)
        .task {
            guard let control = source as? any ECGRecordingControl else { return }
            try? await control.startRecording(duration: .seconds(vestDemoSeconds))
            for second in 1...vestDemoSeconds {
                try? await Task.sleep(for: store.isUITesting ? .milliseconds(200) : .seconds(1))
                if Task.isCancelled { return }
                withAnimation { progress = Double(second) / Double(vestDemoSeconds) }
            }
            phase = .waiting
        }
    }

    private var waiting: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
                .padding(.top, 40)
            Group {
                if device == .vest {
                    Text("Getting the recording from the vest…")
                } else {
                    Text("Waiting for the watch. This can take up to a minute.")
                }
            }
            .foregroundStyle(.secondary)
        }
        .task { await fetchBaseline() }
    }

    private func problem(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.bubble.fill")
                .font(.system(size: 48))
                .foregroundStyle(.orange)
                .padding(.top, 24)
            Text(message)
                .multilineTextAlignment(.center)
        }
    }

    private func review(_ candidate: Baseline) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New recording")
                .font(.headline)
            if let channel = candidate.recording?.primaryChannel {
                ECGStrip(waveform: channel.waveform)
            } else {
                ECGStrip(heartRate: candidate.heartRate, seconds: 6)
            }
            LabeledContent("Heart rate", value: String(localized: "\(candidate.heartRate) bpm"))
            if store.baseline.heartRate > 0 {
                LabeledContent("Current baseline", value: String(localized: "\(store.baseline.heartRate) bpm"))
            }
        }
    }

    private func start() {
        let source = store.makeSource(for: device)
        self.source = source
        progress = 0
        phase = source.capabilities.controlsRecording ? .recording : .waiting
    }

    private func fetchBaseline() async {
        guard let source else { return }
        let recording: ECGRecording?
        do {
            try await source.prepare()
            recording = try await source.nextRecording(after: searchStart, timeout: store.fetchTimeout)
        } catch {
            if Task.isCancelled { return }
            recording = nil
        }
        if Task.isCancelled { return }
        guard let recording else {
            phase = .problem(device == .vest
                ? String(localized: "No recording from the vest yet. Make sure it's switched on and close to the phone, then try again.")
                : String(localized: "No new recording from the watch yet. Make sure it finished, keep this phone nearby and unlocked, and check that this app can read ECG data in Health."))
            return
        }
        let quality = RecordingQualityCheck.evaluate(recording)
        guard quality.failedLayer == nil else {
            searchStart = recording.endDate
            phase = .problem(String(localized: "The recording isn't clear enough for a baseline. Record it again, then check again."))
            return
        }
        phase = .review(Baseline(
            recordedAt: recording.startDate,
            heartRate: Int((recording.deviceInterpretation?.heartRate ?? quality.beats.heartRate ?? 0).rounded()),
            source: String(localized: "Clinic visit, \(store.child.careTeamName)"),
            device: device,
            recording: recording
        ))
    }
}
```

- [ ] **Step 8: The doctor sees every lead**

Replace the whole of `ECG/Features/Doctor/DoctorHistoryView.swift` with:

```swift
import SwiftUI

/// Doctor view of one recording: the reasons, every lead, and what the device said itself.
struct DoctorRecordingDetailView: View {
    @Environment(DemoStore.self) private var store
    let entry: RecordingEntry
    @State private var lead: ECGLead?

    var body: some View {
        List {
            Section {
                DoctorStatusBadge(status: entry.status)
                LabeledContent("Date", value: entry.date.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Length", value: formattedDuration(entry.duration))
                LabeledContent("Device", value: entry.recording?.deviceModel ?? entry.device.title)
                if let interpretation = entry.recording?.deviceInterpretation {
                    LabeledContent("Device reading", value: interpretation.rhythm.doctorDescription)
                }
                LabeledContent("Heart rate", value: String(localized: "\(entry.heartRate) bpm (baseline \(store.baseline.heartRate))"))
            }
            Section {
                ForEach(entry.reasons, id: \.self) { reason in
                    Label(reason, systemImage: "text.magnifyingglass")
                }
            } header: {
                Text("Model reasons · doctor only")
            } footer: {
                Text("From \(entry.analyzerVersion ?? String(localized: "demo data")), not the final model.")
            }
            waveformSection
            Section("Signs the parent noticed") {
                if entry.symptoms.isEmpty {
                    Text("Not answered").foregroundStyle(.secondary)
                } else {
                    ForEach(Symptom.allCases.filter(entry.symptoms.contains)) { symptom in
                        Label(symptom.title, systemImage: symptom.symbol)
                    }
                }
            }
            Section("Parent's note") {
                if entry.notes.isEmpty {
                    Text("No note").foregroundStyle(.secondary)
                } else {
                    Text(entry.notes)
                }
            }
        }
        .navigationTitle("Recording")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var waveformSection: some View {
        if let recording = entry.recording,
           let shown = recording.channel(lead ?? recording.primaryChannel?.lead ?? .ii) {
            Section {
                if recording.availableLeads.count > 1 {
                    Picker("Lead", selection: Binding(get: { shown.lead }, set: { lead = $0 })) {
                        ForEach(recording.availableLeads) { lead in
                            Text(lead.rawValue).tag(lead)
                        }
                    }
                }
                ECGStrip(waveform: shown.waveform)
                    .listRowInsets(EdgeInsets())
            } header: {
                Text("Waveform · lead \(shown.lead.rawValue)")
            }
        } else {
            Section("Waveform (demo)") {
                ECGStrip(heartRate: entry.heartRate, irregular: entry.status == .abnormal)
                    .listRowInsets(EdgeInsets())
            }
        }
    }
}
```

- [ ] **Step 9: Facilitator watch picker**

In `ECG/Features/Facilitator/FacilitatorPanel.swift`, replace

```swift
                    Picker("Apple Watch data", selection: $store.watchDataMode) {
                        ForEach(WatchDataMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
```

with

```swift
                    Picker("Apple Watch data", selection: Binding(
                        get: { store.sourceModes[.appleWatch] ?? .simulated },
                        set: { store.sourceModes[.appleWatch] = $0 }
                    )) {
                        // Files arrive with the data sources section in Task 9.
                        ForEach(SourceMode.available(for: .appleWatch).filter { $0 != .file }) { mode in
                            Text(mode.title(for: .appleWatch)).tag(mode)
                        }
                    }
```

- [ ] **Step 10: Remove the old watch tests; rename the UI test identifier**

In `ECGTests/ECGTests.swift`:
1. Delete the `private func watchRecording(` helper at the top.
2. Delete the whole `WatchRecordingCheckTests`, `WatchAnalyzerTests` and `SimulatedWatchScenarioTests` structs; they are replaced by Tasks 4, 5 and this task.
3. In `BeatDetectorTests.noiseDoesNotLookLikeAHeartbeat`, replace `WatchRecordingCheck.minimumShapeConsistency` with `RecordingQualityCheck.minimumShapeConsistency`.

In `ECGUITests/ECGUITests.swift`, replace `app.buttons["watch.continue"]` with `app.buttons["check.continue"]`.

- [ ] **Step 11: Run all unit tests**

Run with `-only-testing:ECGTests`. Expected: `TEST SUCCEEDED`.

Fix any leftover references the compiler reports: `WatchRecording`, `WatchDataMode`, `watchTimeout`, `.waveform` on a baseline or entry. Each has a direct replacement above.

- [ ] **Step 12: Run all UI tests**

Run with `-only-testing:ECGUITests`. Expected: all 13 pass. These matter most here:
- `testAppleWatchRecording`: watch through `RecordingCheckView`.
- `testDoctorAccessAndHandBack`: a watch baseline shows "Waveform · lead I (Apple Watch)".
- `testFirstClinicVisit`: the vest baseline now comes from `SimulatedVestSource`.

- [ ] **Step 13: Commit**

```bash
git add -A ECG ECGTests ECGUITests
git commit -m "Read Apple Watch through ECGSource and check every recording on one screen"
```

---

### Task 8: The vest through `ECGSource`, and demo data through the real pipeline

**Files:**
- Rewrite: `ECG/Features/Recording/RecordingFlow.swift`
- Rename and rewrite: `ECG/Features/Recording/VestCheckView.swift` → `ECG/Features/Recording/LiveCheckView.swift`
- Modify: `ECG/Features/Recording/RecordView.swift`, `GetReadyView.swift`, `SignalCheckRows.swift`
- Modify: `ECG/Model/DemoData.swift`, `ECG/Model/DemoStore.swift`, `ECG/Model/Models.swift` (`DemoScenario`)
- Test: `ECGTests/RecordingFlowTests.swift`

**Interfaces:**
- **Consumes:** everything from Tasks 1–7.
- **Produces:**
  - `RecordingFlow.Step` = `.guide .liveCheck .record .signalLost .check .result .practiceDone`
  - `RecordingFlow.step(after:capabilities:)`, `RecordingFlow.start(with:store:guided:)`, `RecordingFlow.advance(from:)`
  - `LiveCheck.states(status:finished:layers:)`
  - `DemoStore.liveCheckTimeout`, `DemoStore.capabilities(for:)`
  - `DemoData.history()`, `DemoData.baseline`, which now carries a recording
  - `DemoData.vestResult` is removed. `DemoData.entry(status:date:duration:notes:symptoms:baselineHeartRate:)` keeps its signature but carries no recording.

- [ ] **Step 1: Write the failing test**

Create `ECGTests/RecordingFlowTests.swift`:

```swift
import Foundation
import Testing
@testable import ECG

@MainActor
struct RecordingFlowTests {
    @Test func stepsFollowWhatTheSourceCanDo() {
        let vest = SourceCapabilities(reportsStatus: true, controlsRecording: true)
        let statusOnly = SourceCapabilities(reportsStatus: true, controlsRecording: false)
        let controlOnly = SourceCapabilities(reportsStatus: false, controlsRecording: true)
        let finishedRecordings = SourceCapabilities(reportsStatus: false, controlsRecording: false)

        #expect(RecordingFlow.step(after: .guide, capabilities: vest) == .liveCheck)
        #expect(RecordingFlow.step(after: .liveCheck, capabilities: vest) == .record)
        #expect(RecordingFlow.step(after: .record, capabilities: vest) == .check)
        #expect(RecordingFlow.step(after: .liveCheck, capabilities: statusOnly) == .check)
        #expect(RecordingFlow.step(after: .guide, capabilities: controlOnly) == .record)
        #expect(RecordingFlow.step(after: .guide, capabilities: finishedRecordings) == .check)
    }

    @Test func theSimulatedVestStartsWithTheLiveCheck() {
        let flow = RecordingFlow()
        flow.start(with: .vest, store: DemoStore(), guided: false)
        #expect(flow.path == [.liveCheck])
        #expect(flow.device == .vest)
        #expect(flow.source is SimulatedVestSource)
    }

    @Test func aVestFileGoesStraightToTheCheck() {
        let store = DemoStore()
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
}

@MainActor
struct DemoDataTests {
    @Test func theDemoBaselineHasAVestRecording() {
        let baseline = DemoData.baseline
        #expect(baseline.recording?.storedLeads == [.i, .ii, .v1])
        #expect(baseline.heartRate == DemoData.restingHeartRate)
    }

    @Test func theDemoHistoryIsAnalysedByTheRules() {
        let history = DemoData.history()
        #expect(history.map(\.status) == [.noChange, .unsure, .noChange])
        #expect(history.allSatisfy { $0.recording != nil && $0.analyzerVersion == RuleBasedAnalyzer().version })
        #expect(history[1].reasons.contains { $0.contains("vs baseline 104 bpm") })
        #expect(history[1].notedSymptoms == [.tiresQuickly])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run with `-only-testing:ECGTests/RecordingFlowTests`. Expected: the build fails because `.liveCheck`, `start(with:store:guided:)` and `LiveCheck` don't exist.

- [ ] **Step 3: Rewrite `ECG/Features/Recording/RecordingFlow.swift`**

Replace the `RecordingFlow` class and the `RecordingFlowView` struct; keep `FlowLeadingAction`, `FlowToolbar` and the `flowToolbar` extension as they are.

```swift
import SwiftUI

/// State for one pass through the guided recording flow.
@Observable
final class RecordingFlow {
    enum Step: Hashable {
        case guide
        case liveCheck
        case record
        case signalLost
        case check
        case result
        case practiceDone
    }

    /// Practice with the nurse at the first visit: nothing is saved and there's no result.
    let isPractice: Bool
    var path: [Step] = []
    var readyItems: Set<ReadyItem> = []
    var savedEntryID: RecordingEntry.ID?
    var showEmergency = false
    /// Only recordings that start after this belong to this attempt.
    var searchStart = Date.now
    /// The device this attempt uses. Set when the parent continues from Get ready.
    var device = RecordingDevice.vest
    /// Where this attempt's recording comes from.
    @ObservationIgnored var source: (any ECGSource)?

    /// Closes the whole full-screen flow. Set by `RecordingFlowView`.
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var onPracticeDone: () -> Void = {}

    init(isPractice: Bool = false) {
        self.isPractice = isPractice
    }

    /// The flow follows what the source can do, not which device it is.
    static func step(after step: Step, capabilities: SourceCapabilities) -> Step {
        switch step {
        case .guide:
            if capabilities.reportsStatus { return .liveCheck }
            return capabilities.controlsRecording ? .record : .check
        case .liveCheck:
            return capabilities.controlsRecording ? .record : .check
        default:
            return .check
        }
    }

    /// Starts an attempt with `device`: the guide first when `guided`, otherwise its first check.
    /// The search start stays at the flow's start, because parents often record on the watch first.
    func start(with device: RecordingDevice, store: DemoStore, guided: Bool) {
        self.device = device
        let source = store.makeSource(for: device)
        self.source = source
        path.append(guided ? .guide : Self.step(after: .guide, capabilities: source.capabilities))
    }

    func advance(from step: Step) {
        guard let source else { return }
        path.append(Self.step(after: step, capabilities: source.capabilities))
    }

    /// Saves the checked recording and shows the result. Practice recordings are never saved.
    func finish(with result: PendingResult, store: DemoStore) {
        guard !isPractice else {
            path.append(.practiceDone)
            return
        }
        let entry = result.entry(date: .now, notes: "", symptoms: [])
        store.save(entry)
        savedEntryID = entry.id
        path.append(.result)
    }
}

struct RecordingFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DemoStore.self) private var store
    @State private var flow: RecordingFlow
    private let onPracticeDone: () -> Void

    init(isPractice: Bool = false, onPracticeDone: @escaping () -> Void = {}) {
        _flow = State(initialValue: RecordingFlow(isPractice: isPractice))
        self.onPracticeDone = onPracticeDone
    }

    var body: some View {
        NavigationStack(path: $flow.path) {
            GetReadyView()
                .navigationDestination(for: RecordingFlow.Step.self) { step in
                    switch step {
                    case .guide: guide
                    case .liveCheck: LiveCheckView()
                    case .record: RecordView()
                    case .signalLost: SignalLostView()
                    case .check: RecordingCheckView()
                    case .result: ResultView()
                    case .practiceDone: PracticeDoneView()
                    }
                }
        }
        .environment(flow)
        .sheet(isPresented: $flow.showEmergency) { EmergencyView() }
        .onAppear {
            flow.close = { dismiss() }
            flow.onPracticeDone = onPracticeDone
        }
    }

    @ViewBuilder
    private var guide: some View {
        let next = flow.source.map { RecordingFlow.step(after: .guide, capabilities: $0.capabilities) } ?? .check
        switch flow.device {
        case .vest:
            StepGuideView(
                title: "Put on the vest",
                steps: DeviceGuide.vestSteps(childName: store.child.firstName, position: store.child.position),
                finishTitle: next == .liveCheck ? "Check the vest" : "Get recording"
            ) {
                flow.advance(from: .guide)
            }
        case .appleWatch:
            StepGuideView(
                title: "Apple Watch",
                steps: DeviceGuide.watchSteps(childName: store.child.firstName, position: store.child.position),
                finishTitle: "Get recording"
            ) {
                flow.advance(from: .guide)
            }
        }
    }
}
```

- [ ] **Step 4: Get ready starts the attempt**

In `ECG/Features/Recording/GetReadyView.swift`, replace `start()`, `openGuide()` and `prepareAttempt()` (from Task 7) with:

```swift
    private func start() {
        flow.start(with: device, store: store, guided: isGuided)
    }

    private func openGuide() {
        flow.start(with: device, store: store, guided: true)
    }
```

Then replace `continueLabel` with:

```swift
    private var continueLabel: Text {
        if isGuided { return Text("Continue") }
        return store.capabilities(for: device).reportsStatus ? Text("Check the vest") : Text("Get recording")
    }
```

In `ECG/Model/DemoStore.swift`, add under `fetchTimeout`:

```swift
    /// How long the live check waits for a device to report in.
    var liveCheckTimeout: Duration { isUITesting ? .seconds(5) : .seconds(20) }

    func capabilities(for device: RecordingDevice) -> SourceCapabilities {
        makeSource(for: device).capabilities
    }
```

- [ ] **Step 5: The live check reads the status stream**

In `ECG/Features/Recording/SignalCheckRows.swift`, change `enum CheckRowState {` to `nonisolated enum CheckRowState {`.

Run `git mv ECG/Features/Recording/VestCheckView.swift ECG/Features/Recording/LiveCheckView.swift` and write:

```swift
import SwiftUI

/// Row states for the live check, from the latest status. A row waits until the one above passes.
/// Once the stream has ended (or timed out), anything still open has failed.
nonisolated enum LiveCheck {
    static func states(status: DeviceStatus?, finished: Bool, layers: [SignalLayer]) -> [SignalLayer: CheckRowState] {
        var states: [SignalLayer: CheckRowState] = [:]
        var previousPassed = true
        for layer in layers {
            let state = previousPassed ? state(of: layer, status: status, finished: finished) : .waiting
            states[layer] = state
            previousPassed = state == .passed
        }
        return states
    }

    private static func state(of layer: SignalLayer, status: DeviceStatus?, finished: Bool) -> CheckRowState {
        let open: CheckRowState = finished ? .failed : .checking
        guard let status else { return open }
        switch layer {
        case .received:
            return status.isConnected ? .passed : open
        case .looksLikeECG:
            switch status.heartbeatDetected {
            case .some(true): return .passed
            case .some(false): return .failed
            case .none: return open
            }
        case .electrodes:
            guard let contact = status.electrodeContact else { return open }
            if contact.values.contains(false) { return .failed }
            return contact.count == Electrode.allCases.count ? .passed : open
        }
    }
}

/// The live check before recording, for devices that report their status:
/// connected, a heartbeat, and every electrode on the skin.
struct LiveCheckView: View {
    @Environment(DemoStore.self) private var store
    @Environment(RecordingFlow.self) private var flow

    @State private var status: DeviceStatus?
    @State private var finished = false
    @State private var run = 0

    private var reporter: (any ECGStatusReporting)? { flow.source as? any ECGStatusReporting }
    private var layers: [SignalLayer] { reporter?.reportsHeartbeat == false ? [.received, .electrodes] : SignalLayer.allCases }
    private var states: [SignalLayer: CheckRowState] { LiveCheck.states(status: status, finished: finished, layers: layers) }
    private var failedLayer: SignalLayer? { layers.first { states[$0] == .failed } }
    private var allPassed: Bool { layers.allSatisfy { states[$0] == .passed } }

    private var electrodeStates: [Electrode: CheckRowState] {
        (status?.electrodeContact ?? [:]).mapValues { $0 ? .passed : .failed }
    }

    private var looseElectrodes: [Electrode] {
        electrodeStates.filter { $0.value == .failed }.keys.sorted { $0.number < $1.number }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("We check the vest before recording, so the result can be trusted.")
                    .font(.title3)
                SignalCheckRows(device: flow.device, layers: layers, states: states, waitingNote: "Looking for the vest…")
                SensorDiagram(states: electrodeStates, childName: store.child.firstName)
                    .frame(maxWidth: .infinity)
                    .card()
                if let failedLayer {
                    SignalProblemCard(problem: failedLayer.problem(for: flow.device, childName: store.child.firstName, electrodes: looseElectrodes))
                } else if allPassed {
                    Label("All green. Keep \(store.child.firstName) still while recording.", systemImage: "checkmark.seal.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                        .card()
                }
            }
            .padding()
        }
        .screenBackground()
        .actionBar {
            if failedLayer != nil {
                CheckAgainButton(title: "I've fixed it", action: checkAgain)
            } else if allPassed {
                Button {
                    flow.advance(from: .liveCheck)
                } label: {
                    Text("Start recording").frame(maxWidth: .infinity)
                }
                .wideProminentButton()
                .accessibilityIdentifier("signal.start")
            }
        }
        .navigationTitle("Checking the vest")
        .flowToolbar()
        // Runs again whenever the screen reappears, e.g. after the signal was lost while recording.
        .task(id: run) { await followStatus() }
    }

    private func checkAgain() {
        // The parent has fixed it: the scenario has played out.
        store.consumeScenario()
        run += 1
    }

    private func followStatus() async {
        status = nil
        finished = false
        guard let reporter else { return }
        let deadline = Task {
            try? await Task.sleep(for: store.liveCheckTimeout)
            if !Task.isCancelled { finished = true }
        }
        defer { deadline.cancel() }
        for await update in reporter.statusUpdates() {
            withAnimation { status = update }
            if failedLayer != nil || allPassed { break }
        }
        if Task.isCancelled { return }
        finished = true
    }
}
```

- [ ] **Step 6: The countdown drives the vest**

In `ECG/Features/Recording/RecordView.swift`:
1. Add `@State private var signalLost = false` under `@State private var breathe = false`.
2. Replace the whole `record()` function with:

```swift
    private func record() async {
        guard let control = flow.source as? any ECGRecordingControl else { return }
        try? await control.startRecording(duration: .seconds(total))
        let status = Task { await followStatus() }
        defer { status.cancel() }
        while elapsed < total {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled || signalLost { return }
            withAnimation { elapsed += 1 }
        }
        // The vest now sends its recording; the check screen fetches and checks it.
        flow.path.removeLast()
        flow.path.append(.check)
    }

    /// Movement shows a gentle warning; lost contact stops the recording.
    private func followStatus() async {
        guard let reporter = flow.source as? any ECGStatusReporting else { return }
        var wasRecording = false
        for await status in reporter.statusUpdates() {
            if status.isRecording { wasRecording = true }
            if wasRecording, !status.isRecording {
                signalLost = true
                store.consumeScenario()
                // "Check the vest again" on the next screen goes back to the live check.
                flow.path.removeLast()
                flow.path.append(.signalLost)
                return
            }
            if status.movementDetected {
                store.consumeScenario()
                withAnimation { showMovementWarning = true }
                Task {
                    try? await Task.sleep(for: .seconds(4))
                    withAnimation { showMovementWarning = false }
                }
            }
        }
    }
```

- [ ] **Step 7: Demo data through the pipeline**

In `ECG/Model/DemoData.swift`:

**(a)** Replace the `baseline` property with:

```swift
    static var baseline: Baseline {
        Baseline(
            recordedAt: date(2026, 10, 3),
            heartRate: restingHeartRate,
            source: String(localized: "Clinic visit, RSAB Harapan Kita"),
            device: .vest,
            recording: baselineRecording
        )
    }

    /// Made once per launch: generating and analysing signals is too slow to repeat on every reset.
    private static let baselineRecording = ECGRecording(
        device: .vest,
        deviceModel: String(localized: "Simulated vest"),
        startDate: date(2026, 10, 3),
        channels: SyntheticECGSignal.vestChannels(heartRate: Double(restingHeartRate), seconds: 30)
    )
```

**(b)** Replace `history(baselineHeartRate:)`, `vestResult(status:duration:baselineHeartRate:)` and `entry(...)` with:

```swift
    /// Three past recordings, made the way real ones are: the simulated vest, the signal check, the rules.
    static func history() -> [RecordingEntry] {
        let dated: [(PendingResult, Date, String, Set<Symptom>)] = [
            (historyResults[0], time(18, 6, daysAgo: 1), "", []),
            (historyResults[1], time(8, 3, daysAgo: 1), String(localized: "Seemed more tired than usual after breakfast."), [.tiresQuickly]),
            (historyResults[2], time(18, 1, daysAgo: 2), "", []),
        ]
        return dated.map { result, date, notes, symptoms in
            var entry = result.entry(date: date, notes: notes, symptoms: symptoms)
            entry.recording?.startDate = date.addingTimeInterval(-entry.duration)
            return entry
        }
    }

    private static let historyResults: [PendingResult] = [DemoScenario.normal, .unsure, .normal].map(analysed)

    private static func analysed(_ scenario: DemoScenario) -> PendingResult {
        let baseline = baseline
        guard let recording = SimulatedVestSource.recording(
            for: scenario,
            looseElectrode: .la,
            restingHeartRate: Double(baseline.heartRate),
            endingAt: .now
        ) else {
            preconditionFailure("Demo history uses scenarios that produce a recording")
        }
        let analyzer = RuleBasedAnalyzer()
        let quality = RecordingQualityCheck.evaluate(recording)
        return PendingResult(
            recording: recording,
            analysis: analyzer.result(for: recording, quality: quality, baseline: baseline),
            analyzerVersion: analyzer.version
        )
    }

    /// A history entry without a signal, for tests.
    static func entry(
        status: RecordingStatus,
        date: Date,
        duration: TimeInterval,
        notes: String = "",
        symptoms: Set<Symptom> = [],
        baselineHeartRate: Int
    ) -> RecordingEntry {
        PendingResult(device: .vest, status: status, heartRate: baselineHeartRate, reasons: [], duration: duration, recording: nil, analyzerVersion: nil)
            .entry(date: date, notes: notes, symptoms: symptoms)
    }
```

**(c)** In `ECG/Model/DemoStore.swift` `reset(to:)`, replace `recordings = DemoData.history(baselineHeartRate: baseline.heartRate)` with `recordings = DemoData.history()`.

**(d)** In `ECG/Model/Models.swift` `DemoScenario`, delete `failingLayer`, `warnsAboutMovement`, `losesSignalDuringRecording` and `resultStatus`. The simulators decide these now.

- [ ] **Step 8: Run all unit tests**

Run with `-only-testing:ECGTests`. Expected: `TEST SUCCEEDED`.

- [ ] **Step 9: Run all UI tests**

Run with `-only-testing:ECGUITests`. Expected: all 13 pass. The vest paths now run on `SimulatedVestSource`:
- the first-visit practice;
- the everyday vest recording;
- the loose electrode;
- movement;
- signal lost;
- the abnormal result.

If `testSignalLostRestartsFromTheVestCheck` fails because the loss arrives after the countdown:
1. Confirm that `recordingTimeline` uses the requested 3 s, not the 30 s signal length.
2. Confirm that `RecordView` starts `followStatus()` before its first sleep.

- [ ] **Step 10: Commit**

```bash
git add -A ECG ECGTests
git commit -m "Run the vest through ECGSource and build demo data with the real pipeline"
```

---

### Task 9: Data sources in the facilitator panel, file import, spec update

**Files:**
- Modify: `ECG/Features/Facilitator/FacilitatorPanel.swift`
- Modify: `ECG/Model/DemoStore.swift`
- Modify: `ECGUITests/ECGUITests.swift`
- Modify: `docs/superpowers/specs/2026-10-19-ecg-data-interface-design.md`
- Test: `ECGTests/RecordingFlowTests.swift` (add a suite)

**Interfaces:**
- **Consumes:** `SampleRecording`, `LoadedRecording.read(from:device:)` (Task 6), `sourceModes`, `loadedFiles` (Task 7).
- **Produces:**
  - `DemoStore.useSample(_:for:)`, `DemoStore.useFile(at:for:)`
  - The launch argument `-vestSource <sample raw value>`
  - Identifier `facilitator.source.<device>`

- [ ] **Step 1: Write the failing tests**

Append to `ECGTests/RecordingFlowTests.swift`:

```swift
@MainActor
struct LoadedFileTests {
    @Test func aSampleBecomesTheVestSource() throws {
        let store = DemoStore()
        try store.useSample(.looseElectrode, for: .vest)
        #expect(store.sourceModes[.vest] == .file)
        #expect(store.loadedFiles[.vest]?.name == "sample-loose.csv")
        #expect(store.makeSource(for: .vest) is FileECGSource)
    }

    @Test func theLaunchArgumentLoadsASample() {
        let store = DemoStore.makeForLaunch(arguments: ["-vestSource", "sample-loose"])
        #expect(store.sourceModes[.vest] == .file)
        #expect(store.loadedFiles[.vest]?.recording.storedLeads == [.i, .ii, .v1])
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
```

Add a UI test to `ECGUITests/ECGUITests.swift` after `testLooseElectrodeIsShownAndFixed`:

```swift
    @MainActor
    func testVestFileWithALooseElectrode() throws {
        launch(extraArguments: ["-vestSource", "sample-loose"])
        app.buttons["home.start"].tap()
        tickReadyItems()
        app.buttons["flow.continue"].tap()
        // A file has no live status: the check runs on the recording itself.
        let again = app.buttons["signal.checkAgain"]
        XCTAssert(again.waitForExistence(timeout: 10))
        let problem = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Electrode 2,")).firstMatch
        XCTAssert(problem.exists, "The loose electrode found in the file is named")
        snapshot("43-vest-file-loose-electrode")
    }
```

- [ ] **Step 2: Run the tests to verify they fail**

Run with `-only-testing:ECGTests/LoadedFileTests`. Expected: the build fails with `value of type 'DemoStore' has no member 'useSample'`.

- [ ] **Step 3: Store methods and launch argument**

In `ECG/Model/DemoStore.swift`, add after `makeSource(for:)`:

```swift
    /// Plays a bundled sample as `device`'s recording.
    func useSample(_ sample: SampleRecording, for device: RecordingDevice) throws {
        loadedFiles[device] = try sample.load(as: device)
        sourceModes[device] = .file
    }

    /// Plays a CSV picked in the Files app as `device`'s recording.
    func useFile(at url: URL, for device: RecordingDevice) throws {
        loadedFiles[device] = try LoadedRecording.read(from: url, device: device)
        sourceModes[device] = .file
    }
```

In `makeForLaunch`, before `return store`, add:

```swift
        if let index = arguments.firstIndex(of: "-vestSource"),
           arguments.indices.contains(index + 1),
           let sample = SampleRecording(rawValue: arguments[index + 1]) {
            try? store.useSample(sample, for: .vest)
        }
```

- [ ] **Step 4: The data sources section**

In `ECG/Features/Facilitator/FacilitatorPanel.swift`:
1. Add `import UniformTypeIdentifiers` under `import SwiftUI`.
2. Replace the whole "Apple Watch data" `Section { … }` (header `Text("Apple Watch data")`) with:

   ```swift
                   ForEach(RecordingDevice.allCases) { device in
                       DataSourceSection(device: device)
                   }
   ```

3. Append at the end of the file:

```swift
/// Where one device's recordings come from: the real device, the simulator, or a file.
private struct DataSourceSection: View {
    @Environment(DemoStore.self) private var store
    let device: RecordingDevice

    @State private var showImporter = false
    @State private var loadError: String?

    var body: some View {
        Section {
            Picker("\(device.title) data", selection: mode) {
                ForEach(SourceMode.available(for: device)) { mode in
                    Text(mode.title(for: device)).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("facilitator.source.\(device.rawValue)")
            if store.sourceModes[device] == .file {
                if let file = store.loadedFiles[device] {
                    LabeledContent(file.name) {
                        Text("\(formattedDuration(file.recording.duration)) · \(file.recording.storedLeads.map(\.rawValue).formatted(.list(type: .and)))")
                    }
                } else {
                    Text("No file chosen yet.")
                        .foregroundStyle(.secondary)
                }
                Menu {
                    ForEach(SampleRecording.allCases) { sample in
                        Button(sample.title) {
                            load { try store.useSample(sample, for: device) }
                        }
                    }
                    Button("From Files…", systemImage: "folder") { showImporter = true }
                } label: {
                    Label("Choose a recording", systemImage: "doc.badge.plus")
                }
            }
        } header: {
            Text("\(device.title) data")
        } footer: {
            switch device {
            case .vest:
                Text("Simulated uses the scenario above. A file plays back as if the vest had sent it, showing the path for a vest that only delivers finished recordings. CSV: \"# sampleRate=500\", then columns I, II, V1 (or RA, LA, LL, V1) in mV.")
            case .appleWatch:
                Text("Health reads ECGs recorded on a paired Apple Watch. Simulated uses the scenario above.")
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            load { try store.useFile(at: result.get(), for: device) }
        }
        .alert("Can't read this file", isPresented: hasError) {
            Button("OK") {}
        } message: {
            Text(loadError ?? "")
        }
    }

    private var mode: Binding<SourceMode> {
        Binding(get: { store.sourceModes[device] ?? .simulated }, set: { store.sourceModes[device] = $0 })
    }

    private var hasError: Binding<Bool> {
        Binding(get: { loadError != nil }, set: { if !$0 { loadError = nil } })
    }

    private func load(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            loadError = error.localizedDescription
        }
    }
}
```

- [ ] **Step 5: Update the spec to match what was built**

In `docs/superpowers/specs/2026-10-19-ecg-data-interface-design.md`:

**(a)** In "2. Data model", replace

```swift
    var rhythm: DeviceRhythm   // sinusRhythm, atrialFibrillation, inconclusive(reason), notSet
```

with

```swift
    var rhythm: DeviceRhythm   // sinusRhythm, atrialFibrillation, inconclusiveLow/High/PoorReading/Other, notSet
```

**(b)** In "3. Sources", inside `protocol ECGStatusReporting`, add the line `    var reportsHeartbeat: Bool { get }` above `func statusUpdates()`.

**(c)** In "5. Screens", add a bullet after the "Every path ends…" bullet:

```markdown
- The simulated vest always delivers at least 30 seconds of signal, so the demo's short countdown still gives enough beats; the demo history and the new recordings are 30-second strips.
```

**(d)** In "6. Verification", replace

```markdown
  - The 13 existing UI tests pass with the same accessibility identifiers.
```

with

```markdown
  - The 13 existing UI tests pass. The only identifier change is `watch.continue` → `check.continue`, because the check screen is shared by every device.
```

- [ ] **Step 6: Run the tests**

1. Run with `-only-testing:ECGTests`. Expected: `TEST SUCCEEDED`.
2. Run with `-only-testing:ECGUITests`. Expected: 14 tests pass, including `testVestFileWithALooseElectrode`.

- [ ] **Step 7: Commit**

```bash
git add -A ECG ECGTests ECGUITests docs/superpowers/specs/2026-10-19-ecg-data-interface-design.md
git commit -m "Pick each device's data source in the facilitator panel, including CSV files"
```

---

### Task 10: Verify end to end in the Simulator

**Files:** none changed unless a check fails.

- [ ] **Step 1: Run the full test suite**

Run the test command without `-only-testing`. Expected: `TEST SUCCEEDED`, with every unit test and 14 UI tests.

- [ ] **Step 2: Build, install and launch**

```bash
SIM=61136236-B8AE-4F1D-A23B-26CFF94A05B8
xcodebuild -project ECG.xcodeproj -scheme ECG -destination "platform=iOS Simulator,id=$SIM" \
  -derivedDataPath build/DerivedData build 2>&1 | grep -E "error:|BUILD (SUCCEEDED|FAILED)"
xcrun simctl install $SIM build/DerivedData/Build/Products/Debug-iphonesimulator/ECG.app
xcrun simctl launch $SIM com.danilmasnaviev.ECG -skipSetup
open -a DeviceHub
```

Expected: `BUILD SUCCEEDED`, and the app opens on Home.

- [ ] **Step 3: Drive it and look at each screen**

Take `xcrun simctl io $SIM screenshot <path>.png` after each step and look at the image:
1. **Profile → Doctor access (1234) → a history row.** Expected: "Device: Simulated vest", a Lead menu (I, II, III, aVR, aVL, aVF, V1), a waveform, and "From Prototype rules 0.2…" under the reasons.
2. **Long-press the Home title → Facilitator.** Expected: "ECG vest data" and "Apple Watch data" sections. Choose From file → Choose a recording → "Sample: electrode 2 loose".
3. **Done → Start recording → tick the checklist → Get recording.** Expected: the check fails on "All 5 electrodes touching the skin", the diagram highlights electrode 2, and the button reads "Record again".
4. **Facilitator → ECG vest data → Simulated → record.** Expected: the live check, the countdown, then the result "No change".

- [ ] **Step 4: Fix and commit anything the walk-through found**

If a screen is wrong:
1. Fix it.
2. Rerun the affected tests.
3. Commit with a message naming the fix.

If nothing is wrong, there is nothing to commit.
