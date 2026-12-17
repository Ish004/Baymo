import SwiftUI

nonisolated enum HeartCondition: String, CaseIterable, Identifiable, Codable, Sendable {
    case supraventricularTachycardia
    case slowHeartRate
    case heartBlockOrPacemaker
    case extraBeats
    case leftAtrialIsomerism
    case tetralogyOfFallot
    case ventricularSeptalDefect
    case atrialSeptalDefect
    case transposition
    case other

    var id: Self { self }

    /// Conditions that are themselves a rhythm problem. The first section of the condition picker.
    static var rhythmProblems: [HeartCondition] {
        [.supraventricularTachycardia, .slowHeartRate, .heartBlockOrPacemaker, .extraBeats]
    }

    /// Heart conditions that can bring a rhythm problem. The second section of the condition picker.
    static var withRhythmRisk: [HeartCondition] {
        allCases.filter { !rhythmProblems.contains($0) }
    }

    var title: String {
        switch self {
        case .supraventricularTachycardia: String(localized: "Supraventricular tachycardia (SVT)")
        case .slowHeartRate: String(localized: "Slow heart rate (bradycardia)")
        case .heartBlockOrPacemaker: String(localized: "Heart block or pacemaker")
        case .extraBeats: String(localized: "Extra beats (PACs or PVCs)")
        case .leftAtrialIsomerism: String(localized: "Left atrial isomerism")
        case .tetralogyOfFallot: String(localized: "Tetralogy of Fallot (repaired)")
        case .ventricularSeptalDefect: String(localized: "Ventricular septal defect")
        case .atrialSeptalDefect: String(localized: "Atrial septal defect")
        case .transposition: String(localized: "Transposition of the great arteries")
        case .other: String(localized: "Other heart condition")
        }
    }
}

nonisolated struct ScheduledTime: Identifiable, Hashable {
    let id = UUID()
    var time: Date
}

nonisolated struct ChildProfile: Codable, Sendable {
    var name: String
    var birthDate: Date
    var condition: HeartCondition
    var careTeamName: String
    var careTeamPhone: String
    var heightCM: Double?
    var weightKG: Double?
    var photo: Data?

    var careTeamCallTitle: String {
        if careTeamPhone.filter(\.isNumber).isEmpty { return String(localized: "Add care team contact") }
        return careTeamName.isEmpty ? String(localized: "Call care team") : String(localized: "Call \(careTeamName)")
    }

    var firstName: String {
        name.split(separator: " ").first.map(String.init) ?? name
    }

    var age: Int {
        Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 0
    }
}

/// How the child should be positioned during a recording. Set by the doctor with the recording plan.
nonisolated enum RecordingPosition: String, CaseIterable, Identifiable, Codable, Sendable {
    case lyingOnBack
    case halfSitting
    case sitting

    var id: Self { self }

    var title: String {
        switch self {
        case .lyingOnBack: String(localized: "Lying on the back")
        case .halfSitting: String(localized: "Half-sitting, leaning back")
        case .sitting: String(localized: "Sitting upright")
        }
    }

    func instruction(childName: String) -> String {
        switch self {
        case .lyingOnBack: String(localized: "Lay \(childName) on the back")
        case .halfSitting: String(localized: "Help \(childName) half-sit, leaning back on a pillow")
        case .sitting: String(localized: "Help \(childName) sit upright, back supported")
        }
    }

    var symbol: String {
        switch self {
        case .lyingOnBack: "bed.double.fill"
        case .halfSitting: "sofa.fill"
        case .sitting: "chair.fill"
        }
    }
}

nonisolated enum RecordingDevice: String, CaseIterable, Identifiable, Codable, Sendable {
    case vest
    case appleWatch
    case otherDevice

    var id: Self { self }

    /// Set to true to offer Apple Watch to everyone. The `-appleWatch` launch argument does it for one run.
    nonisolated static let appleWatchEnabled = false

    /// The devices a parent can choose between, in card order.
    static func offered(appleWatch: Bool) -> [RecordingDevice] {
        appleWatch ? [.vest, .appleWatch, .otherDevice] : [.vest, .otherDevice]
    }

    var title: String {
        switch self {
        case .vest: String(localized: "ECG vest")
        case .appleWatch: String(localized: "Apple Watch")
        case .otherDevice: String(localized: "Other device")
        }
    }

    var symbol: String {
        switch self {
        case .vest: "tshirt.fill"
        case .appleWatch: "applewatch"
        case .otherDevice: "doc.text.fill"
        }
    }
}

/// A recorded ECG trace in millivolts.
nonisolated struct Waveform: Codable, Equatable, Sendable {
    var samples: [Float]
    var sampleRate: Double

    var duration: TimeInterval {
        sampleRate > 0 ? Double(samples.count) / sampleRate : 0
    }

    init(samples: [Float], sampleRate: Double) {
        self.samples = samples
        self.sampleRate = sampleRate
    }

    private enum CodingKeys: String, CodingKey {
        case samples, sampleRate
    }

    /// Samples are stored as raw little-endian Float32 bytes (iOS targets are little-endian).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let data = try container.decode(Data.self, forKey: .samples)
        guard data.count % MemoryLayout<Float>.size == 0 else {
            throw DecodingError.dataCorruptedError(
                forKey: .samples, in: container,
                debugDescription: "Sample data is not a whole number of Float32 values")
        }
        var decoded = [Float](repeating: 0, count: data.count / MemoryLayout<Float>.size)
        decoded.withUnsafeMutableBytes { _ = data.copyBytes(to: $0) }
        samples = decoded
        sampleRate = try container.decode(Double.self, forKey: .sampleRate)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let data = samples.withUnsafeBytes { Data($0) }
        try container.encode(data, forKey: .samples)
        try container.encode(sampleRate, forKey: .sampleRate)
    }
}

nonisolated struct Baseline: Codable, Sendable {
    var recordedAt: Date
    var heartRate: Int
    var source: String
    var device: RecordingDevice
    /// The clinic recording itself. The first-visit placeholder has none.
    var recording: ECGRecording?
}

/// What the parent should do now: carry on, contact the doctor, or get help now.
nonisolated enum UrgencyLevel: CaseIterable, Sendable {
    case asUsual
    case contactDoctor
    case getHelpNow

    /// Parent flow: ECG differences prompt doctor review; urgent symptoms escalate separately.
    static func level(for status: RecordingStatus) -> UrgencyLevel {
        switch status {
        case .notAnalyzed: .asUsual
        case .noChange: .asUsual
        case .unsure: .contactDoctor
        case .abnormal: .contactDoctor
        }
    }

    /// What a sign of this tier asks of the parent. Draft, ask RSAB.
    static func level(for tier: SymptomTier) -> UrgencyLevel {
        switch tier {
        case .emergency: .getHelpNow
        case .contactTeam: .contactDoctor
        case .noteForDoctor: .asUsual
        }
    }

    /// 0 for as usual, 1 for contact the doctor, 2 for get help now.
    var severity: Int {
        switch self {
        case .asUsual: 0
        case .contactDoctor: 1
        case .getHelpNow: 2
        }
    }

    /// The most serious of the levels, or `.asUsual` when there are none.
    static func mostSerious(_ levels: [UrgencyLevel]) -> UrgencyLevel {
        levels.max { $0.severity < $1.severity } ?? .asUsual
    }

    /// A draft until RSAB doctors approve the wording.
    var title: CareText { CareContent.urgencyTitle(self) }
    /// One line under the title. A draft too.
    var detail: CareText { CareContent.urgencyDetail(self) }
}

nonisolated enum RecordingStatus: String, Sendable, Codable {
    case notAnalyzed
    case noChange
    case abnormal
    case unsure

    /// Parents see three outcomes: as usual, contact your doctor (unsure), get help now (abnormal).
    var needsDoctor: Bool { self == .unsure || self == .abnormal }

    var severity: Int {
        switch self {
        case .notAnalyzed: -1
        case .noChange: 0
        case .unsure: 1
        case .abnormal: 2
        }
    }

    /// The same words as the result screens, so a check reads the same everywhere. Never "abnormal".
    var parentTitle: String {
        switch self {
        case .notAnalyzed: String(localized: "Recording saved")
        case .noChange: String(localized: "All looks good")
        case .unsure: String(localized: "Unable to determine")
        case .abnormal: String(localized: "Changes detected")
        }
    }

    var parentShortTitle: String {
        switch self {
        case .notAnalyzed: String(localized: "Recording saved")
        case .noChange: String(localized: "All looks good")
        case .unsure: String(localized: "Unable to determine")
        case .abnormal: String(localized: "A change was found")
        }
    }

    var parentSymbol: String {
        switch self {
        case .notAnalyzed: "waveform.path.ecg"
        case .noChange: "checkmark.circle.fill"
        case .unsure: "questionmark.circle.fill"
        case .abnormal: "exclamationmark.circle.fill"
        }
    }

    /// Teal for as usual, yellow for a change and grey otherwise: the History calendar's colours.
    var parentColor: Color {
        switch self {
        case .notAnalyzed: .secondary
        case .noChange: .accentColor
        case .unsure: Color(.systemGray)
        // The History calendar's "change found" yellow (CalendarChange, #FFCC00).
        case .abnormal: Color(red: 1, green: 0.8, blue: 0)
        }
    }

    var doctorTitle: String {
        switch self {
        case .notAnalyzed: String(localized: "Not analysed")
        case .noChange: String(localized: "No change")
        case .abnormal: String(localized: "Abnormal")
        case .unsure: String(localized: "Unsure")
        }
    }

    var doctorSymbol: String {
        switch self {
        case .notAnalyzed: "waveform.path.ecg.rectangle"
        case .noChange: "checkmark.circle.fill"
        case .abnormal: "exclamationmark.triangle.fill"
        case .unsure: "questionmark.circle.fill"
        }
    }

    var doctorColor: Color {
        switch self {
        case .notAnalyzed: .accentColor
        case .noChange: .green
        case .abnormal: .red
        case .unsure: .orange
        }
    }
}

nonisolated enum SymptomTier {
    /// Shows the "get help now" card as soon as it is ticked.
    case emergency
    case contactTeam
    case noteForDoctor
}

/// Signs parents can see: the arrhythmia list from the paediatric cardiologists, for children over about two.
/// Titles, examples and tiers are drafts. Sources and open questions for RSAB are listed in `CareContent`.
nonisolated enum Symptom: String, CaseIterable, Identifiable, Codable, Sendable {
    case racingHeart
    case fainted
    case suddenlyWeak
    case chestPain
    case breathing
    case seizure
    case tiresQuickly
    case fever
    case worried

    var id: Self { self }

    static var signs: [Symptom] {
        allCases.filter { $0 != .worried }
    }

    var title: String {
        switch self {
        case .racingHeart: String(localized: "Heart racing or pounding")
        case .fainted: String(localized: "Fainted or nearly fainted")
        case .suddenlyWeak: String(localized: "Suddenly weak or floppy")
        case .chestPain: String(localized: "Says their chest hurts")
        case .breathing: String(localized: "Short of breath")
        case .seizure: String(localized: "Had a seizure (fit)")
        case .tiresQuickly: String(localized: "Tired quickly")
        case .fever: String(localized: "Fever")
        case .worried: String(localized: "Something else")
        }
    }

    /// Short enough for a pill. The full `title` is the accessibility label and is listed in the info sheet.
    var shortTitle: String {
        switch self {
        case .racingHeart: String(localized: "Heart pounding")
        case .fainted: String(localized: "Fainting")
        case .suddenlyWeak: String(localized: "Sudden weakness")
        case .chestPain: String(localized: "Chest pain")
        case .breathing: String(localized: "Short of breath")
        case .seizure: String(localized: "Seizure")
        case .tiresQuickly: String(localized: "Tired quickly")
        case .fever: String(localized: "Fever")
        case .worried: String(localized: "Something else")
        }
    }

    var example: String {
        switch self {
        case .racingHeart: String(localized: "Says the heart is \"beeping\", or you feel it racing under your hand.")
        case .fainted: String(localized: "Passed out, or very dizzy and had to lie down.")
        case .suddenlyWeak: String(localized: "Had to sit or lie down at once, or fell.")
        case .chestPain: String(localized: "Young children may describe a fast heartbeat as pain.")
        case .breathing: String(localized: "Breathing fast or hard, even at rest.")
        case .seizure: String(localized: "Stiffened or jerked and didn't respond.")
        case .tiresQuickly: String(localized: "Needs more breaks. Quieter or less active than usual.")
        case .fever: String(localized: "High temperature or chills.")
        case .worried: String(localized: "Trust your feeling. Your care team wants to know.")
        }
    }

    var symbol: String {
        switch self {
        case .racingHeart: "bolt.heart"
        case .fainted: "hurricane"
        case .suddenlyWeak: "figure.fall"
        case .chestPain: "bandage"
        case .breathing: "lungs"
        case .seizure: "brain.head.profile"
        case .tiresQuickly: "battery.25percent"
        case .fever: "thermometer.medium"
        case .worried: "ellipsis.circle"
        }
    }

    var tier: SymptomTier {
        switch self {
        case .fainted, .seizure: .emergency
        case .tiresQuickly, .fever: .noteForDoctor
        case .racingHeart, .suddenlyWeak, .chestPain, .breathing, .worried: .contactTeam
        }
    }

    /// Every tier is a draft until RSAB doctors decide.
    var tierNeedsRSABDecision: Bool { true }
}

/// Why a recording was made. `duringSigns` is kept for old data and treated like `.scheduled`.
nonisolated enum RecordingContext: String, Sendable, Codable {
    case scheduled
    case duringSigns
}

nonisolated struct RecordingEntry: Identifiable, Codable, Sendable {
    var id = UUID()
    var patientID: UUID?
    var date: Date
    var duration: TimeInterval
    var status: RecordingStatus
    var heartRate: Int
    /// Doctor-only. Never shown on parent screens.
    var reasons: [String]
    var notes: String
    var symptoms: Set<Symptom>
    var device: RecordingDevice
    /// Which analysis produced the status, for example "Prototype rules 0.2".
    var analyzerVersion: String?
    /// Why it was recorded. Only `.scheduled` recordings can count as checks.
    var context: RecordingContext = .scheduled
    /// The diary entry a during-signs recording belongs to.
    var diaryEntryID: UUID? = nil
    var origin: RecordingOrigin = .unknown

    /// Signs the parent ticked, in list order.
    var notedSymptoms: [Symptom] {
        Symptom.allCases.filter(symptoms.contains)
    }

    var hasNotes: Bool { !notes.isEmpty || !notedSymptoms.isEmpty }
}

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

    func entry(
        date: Date,
        notes: String,
        symptoms: Set<Symptom>,
        context: RecordingContext = .scheduled,
        diaryEntryID: UUID? = nil
    ) -> RecordingEntry {
        RecordingEntry(
            date: date,
            duration: duration,
            status: status,
            heartRate: heartRate,
            reasons: reasons,
            notes: notes,
            symptoms: symptoms,
            device: device,
            analyzerVersion: analyzerVersion,
            context: context,
            diaryEntryID: diaryEntryID,
            origin: recording?.origin ?? .unknown
        )
    }
}

/// The vest's five sensors. Doctors see the codes; parents see where the sensor sits.
nonisolated enum Electrode: String, CaseIterable, Identifiable, Codable, Sendable {
    case ra, la, rl, ll, v1

    var id: Self { self }

    var code: String { rawValue.uppercased() }

    /// Number printed on the vest. Placeholder order until RCBE confirms the real numbering.
    var number: Int {
        switch self {
        case .ra: 1
        case .la: 2
        case .v1: 3
        case .rl: 4
        case .ll: 5
        }
    }

    var name: String {
        switch self {
        case .ra: String(localized: "Right arm")
        case .la: String(localized: "Left arm")
        case .rl: String(localized: "Right leg")
        case .ll: String(localized: "Left leg")
        case .v1: String(localized: "Chest")
        }
    }

    // Placeholder positions until RCBE confirms the vest layout.
    var parentLocation: String {
        switch self {
        case .ra: String(localized: "upper right side of the chest")
        case .la: String(localized: "upper left side of the chest")
        case .rl: String(localized: "lower right side of the tummy")
        case .ll: String(localized: "lower left side of the tummy")
        case .v1: String(localized: "middle of the chest")
        }
    }

    /// Position inside the torso of `SensorDiagram`, seen from the front (the child's right is on the left).
    var diagramPosition: UnitPoint {
        switch self {
        case .ra: UnitPoint(x: 0.27, y: 0.18)
        case .la: UnitPoint(x: 0.73, y: 0.18)
        case .v1: UnitPoint(x: 0.43, y: 0.38)
        case .rl: UnitPoint(x: 0.3, y: 0.82)
        case .ll: UnitPoint(x: 0.7, y: 0.82)
        }
    }

}

/// What the parent confirms on the short Get ready screen, worded for each device.
nonisolated enum ReadyItem: String, CaseIterable, Identifiable {
    case rested
    case position
    case calm
    case deviceOn
    case switchedOn

    var id: Self { self }

    /// The checklist for a scheduled recording, or for one made during signs, which can't wait for rest.
    static func checklist(duringSigns: Bool) -> [ReadyItem] {
        duringSigns ? allCases.filter { $0 != .rested } : allCases
    }

    func title(for device: RecordingDevice, position: RecordingPosition, childName: String) -> String {
        switch (self, device) {
        case (.rested, _): String(localized: "Rested, not straight after sport")
        case (.position, _): position.instruction(childName: childName)
        case (.calm, _): String(localized: "Calm and still")
        case (.deviceOn, .vest): String(localized: "Vest on and fastened")
        case (.deviceOn, .appleWatch): String(localized: "Watch snug on the wrist")
        case (.switchedOn, .vest): String(localized: "Vest switched on")
        case (.switchedOn, .appleWatch): String(localized: "ECG recorded on the watch")
        case (.deviceOn, .otherDevice): String(localized: "Device in place")
        case (.switchedOn, .otherDevice): String(localized: "Recording saved as a CSV file")
        }
    }

    func detail(for device: RecordingDevice) -> String {
        switch (self, device) {
        case (.rested, _): String(localized: "Running or sport just before makes the heart faster.")
        case (.position, _): String(localized: "On a bed or sofa, arms and legs relaxed.")
        case (.calm, _): String(localized: "A favourite toy or a quiet story can help.")
        case (.deviceOn, .vest): String(localized: "All 5 electrodes on bare skin.")
        case (.deviceOn, .appleWatch): String(localized: "The back of the watch touches the skin.")
        case (.switchedOn, .vest): String(localized: "Keep the phone close by.")
        case (.switchedOn, .appleWatch): String(localized: "30 seconds with a finger on the Digital Crown.")
        case (.deviceOn, .otherDevice): String(localized: "Worn as the device's instructions say.")
        case (.switchedOn, .otherDevice): String(localized: "Save it in the Files app.")
        }
    }

    func symbol(for device: RecordingDevice, position: RecordingPosition) -> String {
        switch (self, device) {
        case (.rested, _): "sofa.fill"
        case (.position, _): position.symbol
        case (.calm, _): "face.smiling"
        case (.deviceOn, .vest): "tshirt.fill"
        case (.deviceOn, .appleWatch): "applewatch"
        case (.switchedOn, .vest): "power.circle.fill"
        case (.switchedOn, .appleWatch): "heart.text.square.fill"
        case (.deviceOn, .otherDevice): "waveform.path.ecg"
        case (.switchedOn, .otherDevice): "doc.text.fill"
        }
    }
}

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
        case (.received, .otherDevice): String(localized: "File read")
        case (.looksLikeECG, .otherDevice): String(localized: "Heartbeat found")
        case (.electrodes, .otherDevice): String(localized: "Every lead clear")
        }
    }

    /// What went wrong and how to fix it. `electrodes` are the ones found off the skin.
    /// `shortRecording` is the length of a file recording that is below the minimum; only files use it.
    func problem(
        for device: RecordingDevice,
        stage: CheckStage = .live,
        childName: String,
        electrodes: [Electrode],
        shortRecording: TimeInterval? = nil
    ) -> SignalProblem {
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
        case (.received, .otherDevice):
            return SignalProblem(
                reason: String(localized: "We couldn't read this file."),
                fix: String(localized: "Choose the CSV file your device saved.")
            )
        case (.looksLikeECG, .otherDevice):
            return SignalProblem(
                reason: String(localized: "We can't see a clear heartbeat in this recording."),
                fix: String(localized: "Record again on the device for at least 30 seconds, with \(childName) calm and still. Then choose the new file.")
            )
        case (.electrodes, .otherDevice):
            if let shortRecording {
                let seconds = Int(shortRecording)
                return SignalProblem(
                    reason: String(localized: "This recording is only \(seconds) seconds long."),
                    fix: String(localized: "Record again on the device for at least 30 seconds, then choose the new file.")
                )
            }
            return SignalProblem(
                reason: String(localized: "Part of the recording isn't clear enough to read."),
                fix: String(localized: "Check the electrodes touch the skin, record again on the device, then choose the new file.")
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

nonisolated struct SignalProblem {
    let reason: String
    let fix: String

    /// The same fix, with the source's own explanation as the reason when the error has one.
    /// Without an error, or with one that has no description, the problem stays as it is.
    func explaining(_ error: (any Error)?) -> SignalProblem {
        guard let description = (error as? any LocalizedError)?.errorDescription else { return self }
        return SignalProblem(reason: description, fix: fix)
    }
}

/// Prototype only: what the next attempt should show. Picked in the facilitator panel.
/// Applies to the simulated vest and the simulated Apple Watch.
nonisolated enum DemoScenario: String, CaseIterable, Identifiable {
    case normal
    case noSignal
    case childMoving
    case looseElectrode
    case movementDuringRecording
    case signalLostDuringRecording
    case vestDisconnectedDuringRecording
    case changeInPart
    case abnormal
    case unsure

    var id: Self { self }

    var title: String {
        switch self {
        case .normal: String(localized: "Normal")
        case .noSignal: String(localized: "No signal")
        case .childMoving: String(localized: "Child moving")
        case .looseElectrode: String(localized: "Loose sensor or watch")
        case .movementDuringRecording: String(localized: "Child moving during recording")
        case .signalLostDuringRecording: String(localized: "Signal lost during recording")
        case .vestDisconnectedDuringRecording: String(localized: "Vest disconnected")
        case .changeInPart: String(localized: "Change in part of the recording")
        case .abnormal: String(localized: "Abnormal result")
        case .unsure: String(localized: "Unsure result")
        }
    }

    var detail: String {
        switch self {
        case .normal: String(localized: "All checks pass, result is no change")
        case .noSignal: String(localized: "Vest not found, or no recording from the watch")
        case .childMoving: String(localized: "No clear heartbeat")
        case .looseElectrode: String(localized: "One vest sensor fails, or the watch gives a poor recording")
        case .movementDuringRecording: String(localized: "The recording pauses for 3 seconds, then carries on; poor recording on the watch")
        case .signalLostDuringRecording: String(localized: "The recording pauses for 4 seconds until contact is back; poor recording on the watch")
        case .vestDisconnectedDuringRecording: String(localized: "The recording pauses for 5 seconds until the vest reconnects; poor recording on the watch")
        case .changeInPart: String(localized: "A faster heartbeat from 25% to 75% of the recording")
        case .abnormal: String(localized: "Parent is told to contact the doctor")
        case .unsure: String(localized: "Parent is told to contact the doctor")
        }
    }
}

/// Scripted outcomes apply only to the built-in Demo vest, never to patient measurements.
nonisolated enum DemoResultChoice: String, CaseIterable, Identifiable, Codable, Sendable {
    case usual, changed, unclear, savedOnly
    var id: Self { self }
    var title: String {
        switch self {
        case .usual: "All looks good"
        case .changed: "Changes detected"
        case .unclear: "Unable to determine"
        case .savedOnly: "Saved without analysis"
        }
    }
    var comparison: ECGAnalysisOutput.Comparison? {
        switch self {
        case .usual: .noSignificantChange
        case .changed: .changeDetected
        case .unclear: .inconclusive
        case .savedOnly: nil
        }
    }
    var scriptedStatus: RecordingStatus {
        switch self {
        case .usual, .savedOnly: .notAnalyzed
        case .changed: .abnormal
        case .unclear: .unsure
        }
    }
    init(simulator outcome: VestDemoOutcome) {
        switch outcome {
        case .savedOnly: self = .savedOnly
        case .usual: self = .usual
        case .changed: self = .changed
        case .unclear: self = .unclear
        }
    }
    var signalScenario: DemoScenario {
        self == .changed ? .changeInPart : .normal
    }
}

nonisolated enum RecordingLength: String, CaseIterable, Identifiable {
    case fifteenSeconds
    case oneMinute
    case prescribed

    var id: Self { self }

    var title: String {
        switch self {
        case .fifteenSeconds: String(localized: "15 s")
        case .oneMinute: String(localized: "1 min")
        case .prescribed: String(localized: "Prescribed")
        }
    }
}
