import Foundation
import SwiftData

/// V4 adds patient identity, immutable baseline versions and independent analysis attempts.
enum SchemaV4: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [CarePlanRecord.self, PlanVersionRecord.self, RecordingRecord.self, DiaryEntryRecord.self, BaselineVersionRecord.self, AnalysisAttemptRecord.self]
    }

    /// The one care plan: the child, the baseline, the visits, and the settings that outlive a launch.
    /// The recording plan itself is kept as `PlanVersionRecord`s.
    @Model
    final class CarePlanRecord {
        var childName: String
        var childBirthDate: Date
        var conditionRaw: String
        var careTeamName: String
        var careTeamPhone: String
        var childHeightCM: Double?
        var childWeightKG: Double?
        @Attribute(.externalStorage) var childPhoto: Data?
        var preferencesData: Data?
        var patientID: UUID?
        var activeBaselineID: UUID?

        var lastVisit: Date
        var nextVisit: Date
        /// The parent's reminder times, hour and minute only. Not versioned.
        var reminderTimes: [Date]

        var baselineRecordedAt: Date
        var baselineHeartRate: Int
        var baselineSource: String
        var baselineDeviceRaw: String
        @Attribute(.externalStorage) var baselineSignal: Data?

        var hasCompletedSetup: Bool
        var preferredDeviceRaw: String
        var completedRecordings: [String: Int]
        var snoozedUntil: Date?
        var failedPINAttempts: Int
        var pinLockedUntil: Date?

        init(
            childName: String, childBirthDate: Date, conditionRaw: String,
            careTeamName: String, careTeamPhone: String,
            lastVisit: Date, nextVisit: Date, reminderTimes: [Date],
            baselineRecordedAt: Date, baselineHeartRate: Int, baselineSource: String,
            baselineDeviceRaw: String, baselineSignal: Data?,
            hasCompletedSetup: Bool, preferredDeviceRaw: String,
            completedRecordings: [String: Int], snoozedUntil: Date?,
            failedPINAttempts: Int, pinLockedUntil: Date?
        ) {
            self.childName = childName
            self.childBirthDate = childBirthDate
            self.conditionRaw = conditionRaw
            self.careTeamName = careTeamName
            self.careTeamPhone = careTeamPhone
            self.lastVisit = lastVisit
            self.nextVisit = nextVisit
            self.reminderTimes = reminderTimes
            self.baselineRecordedAt = baselineRecordedAt
            self.baselineHeartRate = baselineHeartRate
            self.baselineSource = baselineSource
            self.baselineDeviceRaw = baselineDeviceRaw
            self.baselineSignal = baselineSignal
            self.hasCompletedSetup = hasCompletedSetup
            self.preferredDeviceRaw = preferredDeviceRaw
            self.completedRecordings = completedRecordings
            self.snoozedUntil = snoozedUntil
            self.failedPINAttempts = failedPINAttempts
            self.pinLockedUntil = pinLockedUntil
        }
    }

    /// One version of the doctor's recording plan.
    @Model
    final class PlanVersionRecord {
        /// The start of the day it took effect.
        var effectiveFrom: Date
        var until: Date
        /// "everyDay", "everyOtherDay", "weekdays", "timesPerWeek" or "timesPerMonth".
        var daysRaw: String
        /// Calendar weekday numbers, 1 = Sunday, for "weekdays".
        var weekdays: [Int]
        /// N, for "timesPerWeek" and "timesPerMonth".
        var timesPerWeek: Int
        var perDay: Int
        /// "atRest" or "setTimes".
        var timingRaw: String
        /// Hour and minute only, for "setTimes".
        var setTimes: [Date]
        var durationMinutes: Int
        var positionRaw: String

        init(
            effectiveFrom: Date, until: Date, daysRaw: String, weekdays: [Int], timesPerWeek: Int,
            perDay: Int, timingRaw: String, setTimes: [Date], durationMinutes: Int, positionRaw: String
        ) {
            self.effectiveFrom = effectiveFrom
            self.until = until
            self.daysRaw = daysRaw
            self.weekdays = weekdays
            self.timesPerWeek = timesPerWeek
            self.perDay = perDay
            self.timingRaw = timingRaw
            self.setTimes = setTimes
            self.durationMinutes = durationMinutes
            self.positionRaw = positionRaw
        }
    }

    @Model
    final class RecordingRecord {
        @Attribute(.unique) var id: UUID
        var patientID: UUID?
        var date: Date
        var duration: Double
        var statusRaw: String
        var heartRate: Int
        var reasons: [String]
        var notes: String
        var symptomsRaw: [String]
        var deviceRaw: String
        var analyzerVersion: String?
        var originRaw: String = "unknown"
        /// "scheduled", or "duringSigns" in old data, which is read as a normal recording.
        var contextRaw: String = "scheduled"
        /// The diary entry a recording made from a note belongs to.
        var diaryEntryID: UUID?
        @Attribute(.externalStorage) var signal: Data?

        init(
            id: UUID, date: Date, duration: Double, statusRaw: String, heartRate: Int,
            reasons: [String], notes: String, symptomsRaw: [String], deviceRaw: String,
            analyzerVersion: String?, contextRaw: String, diaryEntryID: UUID?, signal: Data?
        ) {
            self.id = id
            self.date = date
            self.duration = duration
            self.statusRaw = statusRaw
            self.heartRate = heartRate
            self.reasons = reasons
            self.notes = notes
            self.symptomsRaw = symptomsRaw
            self.deviceRaw = deviceRaw
            self.analyzerVersion = analyzerVersion
            self.contextRaw = contextRaw
            self.diaryEntryID = diaryEntryID
            self.signal = signal
        }
    }

    /// A sign the parent noted in the diary.
    @Model
    final class DiaryEntryRecord {
        @Attribute(.unique) var id: UUID
        var startedAt: Date
        var wasOngoing: Bool
        var loggedAt: Date
        var signsRaw: [String]
        var activityRaw: String?
        var text: String
        var isSpoken: Bool
        /// Each highlight's quote, with its sign at the same place in `highlightSignsRaw`.
        var highlightQuotes: [String]
        var highlightSignsRaw: [String]
        var recordingID: UUID?
        var medicine: String = ""
        var entryKindRaw: String?
        var activityTitle: String = ""
        var endedAt: Date?

        init(
            id: UUID, startedAt: Date, wasOngoing: Bool, loggedAt: Date, signsRaw: [String], activityRaw: String?,
            text: String, isSpoken: Bool, highlightQuotes: [String], highlightSignsRaw: [String], recordingID: UUID?,
            medicine: String = ""
        ) {
            self.medicine = medicine
            self.id = id
            self.startedAt = startedAt
            self.wasOngoing = wasOngoing
            self.loggedAt = loggedAt
            self.signsRaw = signsRaw
            self.activityRaw = activityRaw
            self.text = text
            self.isSpoken = isSpoken
            self.highlightQuotes = highlightQuotes
            self.highlightSignsRaw = highlightSignsRaw
            self.recordingID = recordingID
        }
    }
    @Model
    final class BaselineVersionRecord {
        @Attribute(.unique) var id: UUID
        var createdAt: Date
        @Attribute(.externalStorage) var payload: Data
        init(id: UUID, createdAt: Date, payload: Data) {
            self.id = id; self.createdAt = createdAt; self.payload = payload
        }
    }

    @Model
    final class AnalysisAttemptRecord {
        @Attribute(.unique) var id: UUID
        var recordingID: UUID
        var requestedAt: Date
        var payload: Data
        init(id: UUID, recordingID: UUID, requestedAt: Date, payload: Data) {
            self.id = id; self.recordingID = recordingID; self.requestedAt = requestedAt; self.payload = payload
        }
    }

}
