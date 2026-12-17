import Foundation

/// How urgent a result is. A recording linked to a note also takes the note's signs into account.
nonisolated enum ResultUrgency {
    static func level(status: RecordingStatus, diaryEntryID: UUID?, signs: Set<Symptom>) -> UrgencyLevel {
        let fromStatus = UrgencyLevel.level(for: status)
        guard diaryEntryID != nil else { return fromStatus }
        return UrgencyLevel.mostSerious([fromStatus] + signs.map { UrgencyLevel.level(for: $0.tier) })
    }
}
