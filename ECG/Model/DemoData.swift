import Foundation

/// Hardcoded demo content. The child is made up: Rakha Wijaya. No real patient data.
enum DemoData {
    static let doctorPIN = "1234"
    static let restingHeartRate = 104

    static var child: ChildProfile {
        ChildProfile(
            name: "Rakha Wijaya",
            birthDate: date(2018, 4, 1),
            condition: .supraventricularTachycardia,
            careTeamName: "RSAB Harapan Kita",
            careTeamPhone: "+62 21 0000 0000"
        )
    }

    /// Shown in place of the condition enum, as a clinic link would. Matches the final design.
    static let conditionText = "Arrhythmia"
    static let doctorName = "Dr. Anita Sari"

    /// The last clinic visit was two weeks ago. The demo history runs from it to yesterday.
    static let daysSinceLastVisit = 14

    /// The start of the day of the last clinic visit, when the demo plan started.
    static var lastVisit: Date {
        let today = Calendar.current.startOfDay(for: .now)
        return Calendar.current.date(byAdding: .day, value: -daysSinceLastVisit, to: today) ?? today
    }

    /// One version since the last visit: every day, twice, at rest, until four weeks after the visit.
    static var plan: RecordingPlan {
        let calendar = Calendar.current
        let start = lastVisit
        return RecordingPlan(
            effectiveFrom: start,
            until: calendar.date(byAdding: .day, value: 28, to: start) ?? start,
            days: .everyDay,
            perDay: 2,
            timing: .atRest,
            durationMinutes: 5,
            position: .lyingOnBack
        )
    }

    /// The parent's reminders in the demo.
    static var reminderTimes: [Date] { [time(6, 45), time(15, 30)] }

    /// What the doctor starts from at the first clinic visit.
    static var blankChild: ChildProfile {
        ChildProfile(
            name: "",
            birthDate: Calendar.current.date(byAdding: .year, value: -6, to: .now) ?? .now,
            condition: .other,
            careTeamName: "",
            careTeamPhone: ""
        )
    }

    /// The plan the doctor starts from at the first clinic visit, today.
    static var firstVisitPlan: RecordingPlan { RecordingPlan.defaultPlan(startingOn: .now) }

    /// The parent's reminders before they pick their own.
    static var firstVisitReminderTimes: [Date] { [time(7, 0), time(16, 0)] }

    /// Stands in until the doctor records the real baseline during set-up.
    static var placeholderBaseline: Baseline {
        Baseline(recordedAt: .now, heartRate: 0, source: "", device: .vest)
    }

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

    /// Every day from the last visit until yesterday, newest first. Mostly as usual, with a change, a missed check and
    /// an extra recording here and there. Made the way real recordings are: the simulated vest, the signal check, the rules.
    static func history(now: Date = .now, calendar: Calendar = .current) -> [(entry: RecordingEntry, recording: ECGRecording?)] {
        let today = calendar.startOfDay(for: now)
        let scheduled = (1...daysSinceLastVisit).flatMap { daysAgo -> [(entry: RecordingEntry, recording: ECGRecording?)] in
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { return [] }
            return pastDay(daysAgo).reversed().compactMap { past in
                guard let date = calendar.date(bySettingHour: past.hour, minute: past.minute, second: 0, of: day) else { return nil }
                let result = past.changed ? unsureResult : usualResult
                let entry = result.entry(date: date, notes: past.notes, symptoms: past.symptoms)
                var recording = result.recording
                recording?.startDate = date.addingTimeInterval(-entry.duration)
                return (entry: entry, recording: recording)
            }
        }
        var all = scheduled
        if let day = calendar.date(byAdding: .day, value: -2, to: today),
           let date = calendar.date(bySettingHour: 11, minute: 24, second: 0, of: day) {
            let result = duringSignsResult
            let entry = result.entry(date: date, notes: "", symptoms: [])
            var recording = result.recording
            recording?.startDate = date.addingTimeInterval(-entry.duration)
            all.append((entry: entry, recording: recording))
        }
        return all.sorted { $0.entry.date > $1.entry.date }
    }

    /// The diary entry that the during-signs recording in `history()` is linked to.
    private static let duringSignsDiaryID = UUID()

    /// What the parent noted, newest first. The first entry is linked to the recording during signs in `history`.
    static func diary(
        now: Date = .now,
        calendar: Calendar = .current,
        history: [(entry: RecordingEntry, recording: ECGRecording?)]? = nil
    ) -> [DiaryEntry] {
        let history = history ?? Self.history(now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        func at(_ daysAgo: Int, _ hour: Int, _ minute: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        func entry(
            _ daysAgo: Int, _ hour: Int, _ minute: Int,
            sign: Symptom, activity: DiaryActivity, text: String = "", ongoing: Bool = false
        ) -> DiaryEntry {
            let startedAt = at(daysAgo, hour, minute)
            return DiaryEntry(
                startedAt: startedAt,
                wasOngoing: ongoing,
                loggedAt: startedAt.addingTimeInterval(ongoing ? 2 * 60 : 30 * 60),
                signs: [sign],
                activity: activity,
                text: text,
                isSpoken: false,
                highlights: [],
                recordingID: nil
            )
        }
        var spoken = entry(
            2, 11, 20, sign: .racingHeart, activity: .afterSport,
            text: String(localized: "After PE, my child said the heart was beeping and had to sit down."), ongoing: true
        )
        spoken.id = duringSignsDiaryID
        spoken.isSpoken = true
        spoken.highlights = [DiaryHighlight(quote: String(localized: "beeping"), sign: .racingHeart)]
        spoken.recordingID = nil
        return [
            entry(1, 19, 30, sign: .fever, activity: .resting, text: String(localized: "Felt warm in the evening.")),
            spoken,
            entry(5, 10, 40, sign: .racingHeart, activity: .playingOrSport, text: String(localized: "Heart racing while playing football.")),
            entry(6, 7, 5, sign: .tiresQuickly, activity: .justWokeUp, text: String(localized: "Woke up very tired, didn't want breakfast.")),
            entry(8, 11, 5, sign: .racingHeart, activity: .afterSport),
        ]
    }

    private struct PastRecording {
        var hour: Int
        var minute: Int
        /// Unsure instead of as usual.
        var changed = false
        var notes = ""
        var symptoms: Set<Symptom> = []
    }

    /// The day's recordings, oldest first. Two checks at rest, soon after the 06:45 and 15:30 reminders.
    private static func pastDay(_ daysAgo: Int) -> [PastRecording] {
        switch daysAgo {
        case 1:
            [
                PastRecording(hour: 7, minute: 3, changed: true,
                              notes: String(localized: "Seemed more tired than usual after breakfast."), symptoms: [.tiresQuickly]),
                PastRecording(hour: 15, minute: 44),
            ]
        case 3:
            // Both checks done, then one more in the evening: an extra.
            [
                PastRecording(hour: 7, minute: 6),
                PastRecording(hour: 15, minute: 42),
                PastRecording(hour: 18, minute: 20, notes: String(localized: "Checked again, the first one felt rushed.")),
            ]
        case 4:
            // The second check was missed.
            [PastRecording(hour: 7, minute: 8)]
        case 5:
            [
                PastRecording(hour: 7, minute: 1),
                PastRecording(hour: 15, minute: 47, changed: true,
                              notes: String(localized: "Felt warm after school."), symptoms: [.fever]),
            ]
        default:
            [PastRecording(hour: 7, minute: daysAgo * 7 % 10), PastRecording(hour: 15, minute: 40 + daysAgo * 3 % 10)]
        }
    }

    /// Made once per launch: the 170 bpm recording during signs.
    private static let duringSignsResult: PendingResult = {
        let baseline = DemoData.baseline
        let recording = ECGRecording(
            device: .vest,
            deviceModel: String(localized: "Simulated vest"),
            startDate: .now,
            channels: SyntheticECGSignal.vestChannels(heartRate: 170, seconds: 30)
        )
        let analyzer = RuleBasedAnalyzer()
        let quality = RecordingQualityCheck.evaluate(recording)
        return PendingResult(
            recording: recording,
            analysis: analyzer.result(for: recording, quality: quality, baseline: baseline),
            analyzerVersion: analyzer.version
        )
    }()

    private static let usualResult = analysed(.normal)
    private static let unsureResult = analysed(.unsure)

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

    static func time(_ hour: Int, _ minute: Int, daysAgo: Int = 0) -> Date {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        DateComponents(calendar: .current, year: year, month: month, day: day).date ?? .now
    }
}
