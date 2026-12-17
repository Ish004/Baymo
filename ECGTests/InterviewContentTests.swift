import Testing
@testable import ECG

struct InterviewContentTests {
    @Test func signsAreTheArrhythmiaList() {
        #expect(Symptom.allCases == [.racingHeart, .fainted, .suddenlyWeak, .chestPain, .breathing, .seizure, .tiresQuickly, .fever, .worried])
        #expect(Symptom.signs.count == 8)
        #expect(Symptom(rawValue: "blueLips") == nil)
        #expect(Symptom.allCases.allSatisfy { $0.tierNeedsRSABDecision })
    }
    @Test func titlesMatchTheSpecTable() {
        let expected: [Symptom: String] = [
            .racingHeart: "Heart racing or pounding", .fainted: "Fainted or nearly fainted",
            .suddenlyWeak: "Suddenly weak or floppy", .chestPain: "Says their chest hurts",
            .breathing: "Short of breath", .seizure: "Had a seizure (fit)",
            .tiresQuickly: "Tired quickly", .fever: "Fever", .worried: "Something else",
        ]
        #expect(expected.count == Symptom.allCases.count)
        for symptom in Symptom.allCases {
            #expect(symptom.title == expected[symptom])
        }
    }
    @Test func tiers() {
        #expect(Symptom.allCases.filter { $0.tier == .emergency } == [.fainted, .seizure])
        #expect(Symptom.allCases.filter { $0.tier == .noteForDoctor } == [.tiresQuickly, .fever])
        #expect(Symptom.allCases.filter { $0.tier == .contactTeam } == [.racingHeart, .suddenlyWeak, .chestPain, .breathing, .worried])
    }
    @Test func urgencyFromTiers() {
        #expect(UrgencyLevel.level(for: SymptomTier.emergency) == .getHelpNow)
        #expect(UrgencyLevel.level(for: SymptomTier.contactTeam) == .contactDoctor)
        #expect(UrgencyLevel.level(for: SymptomTier.noteForDoctor) == .asUsual)
        #expect(UrgencyLevel.mostSerious([.asUsual, .contactDoctor]) == .contactDoctor)
        #expect(UrgencyLevel.mostSerious([]) == .asUsual)
    }
    @Test func conditionsListRhythmProblemsFirst() {
        #expect(HeartCondition.rhythmProblems == [.supraventricularTachycardia, .slowHeartRate, .heartBlockOrPacemaker, .extraBeats])
        #expect(HeartCondition.allCases == HeartCondition.rhythmProblems + HeartCondition.withRhythmRisk)
        #expect(HeartCondition.withRhythmRisk.first == .leftAtrialIsomerism)
        #expect(HeartCondition.withRhythmRisk.last == .other)
    }
    @Test func checklistLeavesOutRestedDuringSigns() {
        #expect(ReadyItem.checklist(duringSigns: false) == [.rested, .position, .calm, .deviceOn, .switchedOn])
        #expect(ReadyItem.checklist(duringSigns: true) == [.position, .calm, .deviceOn, .switchedOn])
        #expect(ReadyItem.rested.title(for: .vest, position: .lyingOnBack, childName: "Ish") == "Rested, not straight after sport")
        #expect(ReadyItem.calm.title(for: .vest, position: .lyingOnBack, childName: "Ish") == "Calm and still")
    }
    @Test func whatWeComparedIsADraft() {
        let text = CareContent.whatWeCompared(childName: "Ish")
        #expect(text.text.contains("doesn't look for ST changes"))
        #expect(text.isApproved == false)
    }
    @Test func theDemoChildIsIsh() {
        #expect(DemoData.child.name == "Rakha Wijaya")
        #expect(DemoData.child.firstName == "Rakha")
        #expect(DemoData.child.condition == .supraventricularTachycardia)
    }
}
