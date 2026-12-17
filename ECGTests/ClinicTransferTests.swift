import Foundation
import Testing
@testable import ECG

@MainActor
struct ClinicWireTests {
    @Test func codeExpiresAtFiveMinutesAndKeepsLeadingZeros() {
        let issued = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(!ClinicTransfer.codeIsExpired(issuedAt: issued, now: issued.addingTimeInterval(299)))
        #expect(ClinicTransfer.codeIsExpired(issuedAt: issued, now: issued.addingTimeInterval(300)))
        #expect(ClinicNearbyCode.isWellFormed("048213"))
        #expect(!ClinicNearbyCode.isWellFormed("48213"))
        #expect("048213" != "48213")
    }

    @Test func aLargeRecordingRoundTripsThroughChunks() throws {
        let recording = ClinicRecordingPayload(
            id: UUID(),
            startDate: Date(timeIntervalSince1970: 1_700_000_000),
            duration: 30,
            parentStatus: .noChange,
            heartRate: 88,
            prMS: nil,
            qrsMS: nil,
            axisDegrees: nil,
            signalQuality: "",
            samples: StoredECGPayload(leads: [
                StoredECGLead(name: "II", sampleRate: 500, samples: Array(repeating: 1, count: 20_000))
            ])
        )
        let frames = try ClinicWire.frames(for: ClinicWireMessage.recording(recording, index: 0, count: 1))
        #expect(frames.count > 1)
        var inbox = ClinicWireInbox()
        var incoming: ClinicIncoming?
        for frame in frames {
            if let message = try inbox.take(frame) {
                incoming = message
            }
        }
        guard case .recording(let decoded, 0, 1) = incoming else {
            Issue.record("The chunked recording did not reassemble")
            return
        }
        #expect(decoded == recording)
    }

    @Test func aChunkInsideAChunkIsRejected() throws {
        let inner = try ClinicWire.encode(ClinicWireMessage(
            type: .chunk, index: 0, count: 1, id: UUID(), data: Data([1, 2, 3])
        ))
        let outer = try ClinicWire.encode(ClinicWireMessage(
            type: .chunk, index: 0, count: 1, id: UUID(), data: inner
        ))
        var inbox = ClinicWireInbox()
        #expect(throws: ClinicWireError.badChunk) {
            _ = try inbox.take(outer)
        }
    }

    @Test func aLinkWithoutCompleteDoesNotApply() throws {
        let payload = sampleLink()
        var exchange = ClinicLinkExchange()
        #expect(exchange.receive(.codeResult(accepted: true, reason: nil)) == .waiting)
        #expect(exchange.receive(.link(payload)) == .waiting)
        let store = DemoStore(start: .firstVisit)
        let originalName = store.child.name
        let recordingID = UUID()
        let diaryID = UUID()
        store.save(RecordingEntry(
            id: recordingID, date: .now, duration: 30, status: .noChange,
            heartRate: 80, reasons: [], notes: "", symptoms: [], device: .vest
        ), recording: nil)
        store.addDiaryEntry(DiaryEntry(
            id: diaryID, startedAt: .now, wasOngoing: false, loggedAt: .now,
            signs: [.fever], activity: nil, text: "hot", isSpoken: false, highlights: [], recordingID: nil
        ))
        #expect(store.child.name == originalName)
        #expect(!store.preferences.isClinicLinked)
        #expect(store.recordings.contains { $0.id == recordingID })
        #expect(store.diary.contains { $0.id == diaryID })
        #expect(exchange.receive(.complete) == .finished(payload))

        var dropped = ClinicLinkExchange()
        _ = dropped.receive(.codeResult(accepted: true, reason: nil))
        #expect(dropped.receive(.complete) == .failed)
    }

    @Test func aFinishedLinkReplacesTheProfileAndKeepsHistory() throws {
        let store = DemoStore(start: .firstVisit)
        let recordingID = UUID()
        let diaryID = UUID()
        let recordedAt = Date(timeIntervalSince1970: 1_700_000_100)
        store.save(RecordingEntry(
            id: recordingID, date: recordedAt, duration: 30, status: .noChange,
            heartRate: 80, reasons: [], notes: "", symptoms: [], device: .vest
        ), recording: nil)
        store.addDiaryEntry(DiaryEntry(
            id: diaryID, startedAt: recordedAt, wasOngoing: false, loggedAt: recordedAt,
            signs: [.fever], activity: nil, text: "hot", isSpoken: false, highlights: [],
            recordingID: nil, medicine: "Calpol"
        ))
        let visitEnd = store.nextVisit
        let position = store.plan.position
        let payload = sampleLink(id: UUID(), recordedAt: recordedAt)
        store.applyClinicLink(payload, at: recordedAt)

        #expect(store.patientID == payload.profile.id)
        #expect(store.preferences.isClinicLinked)
        #expect(store.child.name == "Rakha Wijaya")
        #expect(store.child.birthDate == payload.profile.birthDate)
        #expect(store.child.condition == .ventricularSeptalDefect)
        #expect(store.preferences.clinicSetupNotes == "Lie flat for the check.")
        #expect(store.preferences.clinicRecordWhenSymptoms == true)
        #expect(store.baseline.source == "Clinic")
        #expect(store.plan.durationMinutes == 7)
        #expect(store.plan.perDay == 1)
        #expect(store.plan.days == .everyDay)
        #expect(store.plan.position == position)
        #expect(store.nextVisit == visitEnd)
        if case .setTimes(let times) = store.plan.timing {
            let calendar = Calendar.current
            #expect(calendar.component(.hour, from: times[0]) == 8)
            #expect(calendar.component(.minute, from: times[0]) == 30)
        } else {
            Issue.record("The linked schedule did not become a set time")
        }
        #expect(store.recordings.contains { $0.id == recordingID })
        #expect(store.diary.contains { $0.id == diaryID })

        let cursor = Date(timeIntervalSince1970: 1_700_000_500)
        store.preferences.clinicSendCursor = cursor
        store.preferences.careDoctorName = "Current doctor"
        store.applyClinicLink(payload, at: recordedAt)
        #expect(store.preferences.clinicSendCursor == cursor)
        #expect(store.preferences.careDoctorName == "Current doctor")
        var other = payload
        other.profile.id = UUID()
        store.applyClinicLink(other, at: recordedAt)
        #expect(store.preferences.clinicSendCursor == nil)
        #expect(store.preferences.careDoctorName == nil)
    }

    @Test func syncSkipsTheCursorAndKeepsMissedIdsStable() throws {
        let store = DemoStore(start: .firstVisit)
        let calendar = Calendar.current
        let now = Date(timeIntervalSince1970: 1_763_424_000)
        let startDay = calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: now)) ?? now
        let slot = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: startDay) ?? startDay
        let laterDay = calendar.date(byAdding: .day, value: 1, to: startDay) ?? startDay
        let atTime = calendar.date(bySettingHour: 15, minute: 0, second: 0, of: laterDay) ?? slot.addingTimeInterval(31 * 3600)
        var plan = RecordingPlan.defaultPlan(startingOn: startDay)
        plan.perDay = 1
        plan.timing = .setTimes([slot])
        plan.until = calendar.date(byAdding: .day, value: 14, to: startDay) ?? now
        store.plans = PlanHistory([plan])

        let atCursor = UUID()
        let after = UUID()
        store.save(RecordingEntry(
            id: atCursor, date: atTime, duration: 20, status: .noChange,
            heartRate: 0, reasons: [], notes: "", symptoms: [], device: .vest
        ), recording: nil)
        store.save(RecordingEntry(
            id: after, date: atTime.addingTimeInterval(60), duration: 20, status: .abnormal,
            heartRate: 110, reasons: [], notes: "", symptoms: [], device: .vest
        ), recording: nil)
        store.addDiaryEntry(DiaryEntry(
            id: UUID(), startedAt: atTime.addingTimeInterval(120), wasOngoing: false, loggedAt: atTime,
            signs: [.fever], activity: nil, text: "hot", isSpoken: false, highlights: [],
            recordingID: nil, medicine: "Calpol"
        ))
        store.preferences.clinicSendCursor = atTime

        let payload = store.clinicSyncPayload(at: now)
        #expect(!payload.recordings.contains { $0.id == atCursor })
        let sent = try #require(payload.recordings.first { $0.id == after })
        #expect(sent.parentStatus == .changeDetected)
        #expect(sent.heartRate == 110)
        #expect(sent.prMS == nil)
        let diary = try #require(payload.diary.first)
        #expect(diary.text.contains("Calpol"))
        #expect(diary.kind == .symptom)

        let missedID = ClinicSyncBuild.missedID(childID: store.patientID, slot: slot)
        #expect(ClinicSyncBuild.missedID(childID: store.patientID, slot: slot) == missedID)
        #expect(!payload.recordings.contains { $0.id == missedID })

        store.preferences.clinicSendCursor = slot
        #expect(!store.clinicSyncPayload(at: now).recordings.contains { $0.id == missedID })

        store.preferences.clinicSendCursor = nil
        let full = store.clinicSyncPayload(at: now)
        #expect(full.recordings.contains { $0.id == missedID && $0.parentStatus == .missed })
        #expect(full.recordings.contains { $0.id == atCursor })

        let existing = slot
        #expect(ClinicSyncClock.cursorAfterAttempt(
            existing: existing,
            itemDates: [slot.addingTimeInterval(60)],
            finished: false,
            completedAt: now
        ) == existing)
        #expect(ClinicSyncClock.cursorAfterAttempt(
            existing: existing,
            itemDates: [slot.addingTimeInterval(60)],
            finished: true,
            completedAt: now
        ) == slot.addingTimeInterval(60))
        #expect(ClinicSyncClock.advanced(existing: existing, itemDates: [], completedAt: existing.addingTimeInterval(-30)) == existing)
        #expect(ClinicSyncClock.advanced(existing: nil, itemDates: [], completedAt: now) == now)
    }

    @Test func unlinkKeepsTheRecordingAndTheCursor() throws {
        let database = ECGDatabase.inMemory()
        let store = DemoStore(start: .firstVisit, database: database)
        let recordingID = UUID()
        let diaryID = UUID()
        let cursor = Date(timeIntervalSince1970: 1_700_000_500)
        let name = store.child.name
        store.save(RecordingEntry(
            id: recordingID, date: .now, duration: 30, status: .noChange,
            heartRate: 80, reasons: [], notes: "", symptoms: [], device: .vest
        ), recording: nil)
        store.addDiaryEntry(DiaryEntry(
            id: diaryID, startedAt: .now, wasOngoing: false, loggedAt: .now,
            signs: [.fever], activity: nil, text: "hot", isSpoken: false, highlights: [], recordingID: nil
        ))
        store.preferences.clinicLinked = true
        store.preferences.clinicSendCursor = cursor

        store.unlinkClinic()

        #expect(store.preferences.clinicLinked == false)
        #expect(store.preferences.clinicSendCursor == cursor)
        #expect(store.child.name == name)
        #expect(store.recordings.contains { $0.id == recordingID })
        #expect(store.diary.contains { $0.id == diaryID })

        let reopened = DemoStore(start: nil, database: database)
        #expect(reopened.preferences.clinicLinked == false)
        #expect(reopened.preferences.clinicSendCursor == cursor)
        #expect(reopened.child.name == name)
        #expect(reopened.recordings.contains { $0.id == recordingID })
        #expect(reopened.diary.contains { $0.id == diaryID })
    }

    @Test func clearCursorKeepsTheRecording() throws {
        let database = ECGDatabase.inMemory()
        let store = DemoStore(start: .firstVisit, database: database)
        let recordingID = UUID()
        let cursor = Date(timeIntervalSince1970: 1_700_000_500)
        store.save(RecordingEntry(
            id: recordingID, date: cursor, duration: 30, status: .noChange,
            heartRate: 80, reasons: [], notes: "", symptoms: [], device: .vest
        ), recording: nil)
        store.preferences.clinicLinked = true
        store.preferences.clinicSendCursor = cursor

        store.clearClinicSendCursor()

        #expect(store.preferences.clinicSendCursor == nil)
        #expect(store.preferences.clinicLinked == true)
        #expect(store.recordings.contains { $0.id == recordingID })

        let reopened = DemoStore(start: nil, database: database)
        #expect(reopened.preferences.clinicSendCursor == nil)
        #expect(reopened.preferences.clinicLinked == true)
        #expect(reopened.recordings.contains { $0.id == recordingID })
    }

    @Test func aReceiptIsRequiredBeforeTheCursorMoves() throws {
        let data = try ClinicWire.encode(ClinicWireMessage.receipt())
        let incoming = try ClinicIncoming.make(ClinicWire.decodeMessage(data))
        #expect(incoming == .receipt)

        let existing = Date(timeIntervalSince1970: 1_700_000_500)
        let later = existing.addingTimeInterval(60)
        var waiting = ClinicTransferCommit()
        waiting.noteLocalComplete()
        #expect(!waiting.committed)
        #expect(ClinicSyncClock.cursorAfterAttempt(
            existing: existing, itemDates: [later], finished: waiting.committed, completedAt: later
        ) == existing)

        var confirmed = waiting
        let accepted = confirmed.noteReceipt()
        #expect(accepted)
        #expect(ClinicSyncClock.cursorAfterAttempt(
            existing: existing, itemDates: [later], finished: confirmed.committed, completedAt: later
        ) == later)

        var dropped = ClinicTransferCommit()
        dropped.noteLocalComplete()
        dropped.noteCancelledOrDropped()
        let lateReceipt = dropped.noteReceipt()
        #expect(!lateReceipt)
        #expect(!dropped.committed)
        #expect(ClinicSyncClock.cursorAfterAttempt(
            existing: existing, itemDates: [later], finished: dropped.committed, completedAt: later
        ) == existing)
    }

    private func sampleLink(id: UUID = UUID(), recordedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)) -> ClinicLinkPayload {
        ClinicLinkPayload(
            profile: ClinicProfilePayload(
                id: id,
                fullName: "Rakha Wijaya",
                nickname: "Rakha",
                birthDate: Date(timeIntervalSince1970: 1_522_540_800),
                sex: .male,
                conditionText: "Ventricular septal defect",
                setupNotes: "Lie flat for the check."
            ),
            baseline: ClinicBaselinePayload(
                id: UUID(),
                version: 1,
                fileName: "baseline.csv",
                recordedAt: recordedAt,
                createdAt: recordedAt,
                recording: StoredECGPayload(leads: [
                    StoredECGLead(name: "II", sampleRate: 500, samples: Array(repeating: 0.2, count: 20))
                ])
            ),
            schedule: ClinicSchedulePayload(
                cadence: .everyDay,
                weekdays: [],
                durationMinutes: 7,
                reminderHour: 8,
                reminderMinute: 30,
                recordWhenSymptoms: true
            )
        )
    }
}
