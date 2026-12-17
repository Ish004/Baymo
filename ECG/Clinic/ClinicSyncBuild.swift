import CryptoKit
import Foundation

/// Maps this phone's history onto the clinic sync body, and decides the send cursor.
nonisolated enum ClinicSyncBuild {
    static func parentStatus(for status: RecordingStatus) -> ParentRecordingStatus {
        switch status {
        case .noChange: .noChange
        case .unsure: .unsure
        case .notAnalyzed: .notAnalyzed
        case .abnormal: .changeDetected
        }
    }

    static func recordingPayload(_ entry: RecordingEntry, signal: ECGRecording?) -> ClinicRecordingPayload {
        ClinicRecordingPayload(
            id: entry.id,
            startDate: entry.date,
            duration: entry.duration,
            parentStatus: parentStatus(for: entry.status),
            heartRate: entry.heartRate > 0 ? entry.heartRate : nil,
            prMS: nil,
            qrsMS: nil,
            axisDegrees: nil,
            signalQuality: "",
            samples: signal.map(StoredECGPayload.init(recording:)) ?? .empty
        )
    }

    static func diaryPayload(_ entry: DiaryEntry) -> ClinicDiaryPayload {
        let medicine = entry.medicine.trimmingCharacters(in: .whitespacesAndNewlines)
        let text: String
        if medicine.isEmpty {
            text = entry.text
        } else if entry.text.isEmpty {
            text = medicine
        } else {
            text = "\(entry.text)\n\(medicine)"
        }
        let symptomName: String?
        switch entry.kind {
        case .symptom:
            let names = entry.orderedSigns.map(\.shortTitle).joined(separator: ", ")
            symptomName = names.isEmpty ? nil : names
        case .activity:
            let title = entry.activityTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            symptomName = title.isEmpty ? entry.activity?.title : title
        case .journal:
            symptomName = nil
        }
        return ClinicDiaryPayload(
            id: entry.id,
            kind: ClinicDiaryKind(rawValue: entry.kind.rawValue) ?? .journal,
            startedAt: entry.startedAt,
            text: text,
            symptomName: symptomName
        )
    }

    static func missedPayload(childID: UUID, slot: Date) -> ClinicRecordingPayload {
        ClinicRecordingPayload(
            id: missedID(childID: childID, slot: slot),
            startDate: slot,
            duration: 0,
            parentStatus: .missed,
            heartRate: nil,
            prMS: nil,
            qrsMS: nil,
            axisDegrees: nil,
            signalQuality: "",
            samples: .empty
        )
    }

    /// Same child and slot always produce the same id, so a repeated sync updates one Mac row.
    static func missedID(childID: UUID, slot: Date) -> UUID {
        let key = "\(childID.uuidString)|\(slot.timeIntervalSince1970)"
        let digest = Array(SHA256.hash(data: Data(key.utf8)))
        return UUID(uuid: (
            digest[0], digest[1], digest[2], digest[3],
            digest[4], digest[5], digest[6], digest[7],
            digest[8], digest[9], digest[10], digest[11],
            digest[12], digest[13], digest[14], digest[15]
        ))
    }

    static func payload(
        childID: UUID,
        newerThan cursor: Date?,
        recordings: [RecordingEntry],
        signals: [RecordingEntry.ID: ECGRecording],
        missedSlots: [Date],
        diary: [DiaryEntry]
    ) -> ClinicSyncPayload {
        var seen = Set<UUID>()
        let recorded = recordings
            .filter { ClinicTransfer.isNewer($0.date, than: cursor) }
            .map { recordingPayload($0, signal: signals[$0.id]) }
        let missed = missedSlots
            .filter { ClinicTransfer.isNewer($0, than: cursor) }
            .map { missedPayload(childID: childID, slot: $0) }
        let recordingItems = (recorded + missed)
            .sorted { $0.startDate < $1.startDate }
            .filter { seen.insert($0.id).inserted }
        seen.removeAll()
        let diaryItems = diary
            .filter { ClinicTransfer.isNewer($0.startedAt, than: cursor) }
            .sorted { $0.startedAt < $1.startedAt }
            .map(diaryPayload)
            .filter { seen.insert($0.id).inserted }
        return ClinicSyncPayload(
            childID: childID,
            newerThan: cursor,
            recordings: recordingItems,
            diary: diaryItems
        )
    }
}

nonisolated extension StoredECGPayload {
    init(recording: ECGRecording) {
        self.init(leads: recording.channels.map { channel in
            StoredECGLead(
                name: channel.lead.rawValue,
                sampleRate: channel.waveform.sampleRate,
                samples: channel.waveform.samples
            )
        })
    }

    func recording(recordedAt: Date) -> ECGRecording? {
        let channels: [ECGChannel] = leads.compactMap { lead in
            guard let name = ECGLead(rawValue: lead.name), lead.sampleRate > 0, !lead.samples.isEmpty,
                  lead.samples.allSatisfy(\.isFinite) else { return nil }
            return ECGChannel(lead: name, waveform: Waveform(samples: lead.samples, sampleRate: lead.sampleRate))
        }
        guard !channels.isEmpty else { return nil }
        return ECGRecording(
            device: .otherDevice,
            deviceModel: "Clinic",
            startDate: recordedAt,
            channels: channels,
            origin: .imported
        )
    }
}

nonisolated enum ClinicScheduleMap {
    static func days(_ schedule: ClinicSchedulePayload) -> PlanDays {
        switch schedule.cadence {
        case .everyDay:
            .everyDay
        case .specificWeekdays:
            .weekdays(Set(schedule.weekdays.filter { (1...7).contains($0) }))
        case .timesPerWeek(let count):
            .timesPerWeek(max(1, count))
        }
    }

    static func duration(_ minutes: Int) -> Int {
        min(15, max(1, minutes))
    }

    static func reminder(_ schedule: ClinicSchedulePayload, on day: Date, calendar: Calendar = .current) -> Date {
        let hour = min(23, max(0, schedule.reminderHour))
        let minute = min(59, max(0, schedule.reminderMinute))
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }
}

/// Cursor written only after `complete` has been sent and the Mac has not cancelled or dropped.
nonisolated enum ClinicSyncClock {
    static func advanced(existing: Date?, itemDates: [Date], completedAt: Date) -> Date {
        let candidate = itemDates.max() ?? completedAt
        guard let existing else { return candidate }
        return max(existing, candidate)
    }

    /// A cancelled or unfinished send leaves the stored cursor where it was.
    static func cursorAfterAttempt(
        existing: Date?,
        itemDates: [Date],
        finished: Bool,
        completedAt: Date
    ) -> Date? {
        guard finished else { return existing }
        return advanced(existing: existing, itemDates: itemDates, completedAt: completedAt)
    }
}

nonisolated extension HeartCondition {
    /// Matches a clinic condition string to a known title. Anything else stays `.other`.
    static func matching(_ text: String) -> HeartCondition {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .other }
        if let match = allCases.first(where: {
            $0.title.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                || $0.rawValue.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) {
            return match
        }
        return .other
    }
}
