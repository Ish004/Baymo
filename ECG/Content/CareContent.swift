import Foundation

/// One piece of medical wording shown to parents.
/// Every item must come from, and be approved by, RSAB doctors before `isApproved` is set.
nonisolated struct CareText: Identifiable, Sendable {
    let id = UUID()
    let text: String
    let isApproved: Bool
}

/// All medical wording lives here so the team can replace drafts with RSAB-approved text in one place.
///
/// The symptom list (`Symptom`) is a researched draft for RSAB review, based on:
/// - Paediatric cardiologists' arrhythmia sign list, from the interview (tiers are drafts)
/// - CHAT2 parent tool: Gaskin, Smith, Wray, Cardiology in the Young 2023;33:551–6
/// - NHS, Congenital heart disease symptoms: https://www.nhs.uk/conditions/congenital-heart-disease/symptoms/
/// - Oxford University Hospitals, children's CHD parent leaflet: https://www.ouh.nhs.uk/patient-guide/leaflets/files/96012heart.pdf
/// - GOSH, SVT: https://gosh.nhs.uk/conditions-and-treatments/conditions-we-treat/supraventricular-tachycardia
/// - Boston Children's, Heart failure: https://www.childrenshospital.org/conditions/heart-failure
///
/// Open questions for RSAB:
/// - Sources disagree whether a racing heart, fainting and chest pain mean "call an ambulance" (NHS)
///   or "contact the team" (Oxford). See `Symptom.tierNeedsRSABDecision`.
/// - Should ticking an emergency sign show the "get help now" card? (CHAT: any red sign means call an ambulance.)
/// - Should any ticked sign add "tell your care team" to a "No change" result?
/// - RSAB Harapan Kita's own emergency department number.
enum CareContent {
    /// National medical emergency line (PSC 119), Kemenkes: https://kemkes.go.id/id/akses-darurat-medis-119-kini-bisa-melalui-satusehat-mobile
    nonisolated static let ambulanceNumber = "119"
    /// Jakarta's ambulance service also answers 112.
    nonisolated static let generalEmergencyNumber = "112"

    static let symptomWordingApproved = false

    // MARK: First aid (draft)

    /// [Needs doctor check] A draft until RSAB sends approved steps. No note is shown to parents (Ish keeps it in their own notes).
    /// Sources, kept close to their wording:
    /// - "Not responding": RCH Melbourne, First aid – babies, children and teens (DRSABCD),
    ///   https://www.rch.org.au/kidsinfo/fact_sheets/first_aid/ . Compression depth and rate:
    ///   ANZCOR Guideline 12.1, https://www.anzcor.org/home/paediatric-advanced-life-support/guideline-12-1-paediatric-basic-life-support-pbls-for-health-professionals
    /// - "Fainted or very weak" and "Heart racing": Dr. Winda's slow and fast rhythm advice (meeting, 14 Nov 2026)
    ///   and the confirmed symptom levels (fainting: hospital now; heart pounding: doctor within 24 hours).
    /// The doctors plan to base the final steps on the Japanese paediatric arrhythmia guidelines and RCH Melbourne.
    nonisolated static let firstAidApproved = false

    static func firstAidGuides(childName name: String) -> [FirstAidGuide] {
        [
            FirstAidGuide(kind: .notResponding,
                          title: String(localized: "Not responding"),
                          detail: String(localized: "Not waking up, or not breathing normally"),
                          symbol: "person.fill.questionmark",
                          steps: [
                            .init(String(localized: "Check for danger"), String(localized: "Make sure you and \(name) are safe where you are.")),
                            .init(String(localized: "Check for a response"), String(localized: "Call \(name)'s name and gently squeeze their shoulders.")),
                            .init(String(localized: "Call \(ambulanceNumber)"), String(localized: "Put the phone on speaker so your hands are free.")),
                            .init(String(localized: "Open the airway"), String(localized: "Gently tilt \(name)'s head back and lift the chin.")),
                            .init(String(localized: "Check breathing for 10 seconds"), String(localized: "Watch, listen and feel. If \(name) is breathing, roll them onto their side and keep watching.")),
                            .init(String(localized: "Not breathing? Start CPR"), String(localized: "Give 30 firm chest compressions, then 2 breaths. Press down about a third of the chest, 100 to 120 times a minute.")),
                            .init(String(localized: "Keep going until help arrives"), String(localized: "Stop only if \(name) starts breathing. If there's a defibrillator (AED) nearby, use it. It talks you through each step.")),
                          ]),
            FirstAidGuide(kind: .weak,
                          title: String(localized: "Fainted or very weak"),
                          detail: String(localized: "Passed out, or suddenly limp"),
                          symbol: "hurricane",
                          steps: [
                            .init(String(localized: "Go to the emergency room now"), String(localized: "Take \(name) to the nearest emergency room straight away, or call \(ambulanceNumber).")),
                            .init(String(localized: "Watch \(name) closely"), String(localized: "If \(name) stops responding or isn't breathing normally, follow the steps for Not responding.")),
                          ]),
            FirstAidGuide(kind: .racing,
                          title: String(localized: "Heart racing"),
                          detail: String(localized: "\(name) says their heart is racing or pounding"),
                          symbol: "bolt.heart",
                          steps: [
                            .init(String(localized: "Help \(name) rest"), String(localized: "Sit or lie down somewhere calm.")),
                            .init(String(localized: "Check again"), String(localized: "When \(name) has rested, check whether the heart is still racing.")),
                            .init(String(localized: "Record an ECG check"), String(localized: "Start one from Today. It shows \(name)'s doctor what happened.")),
                            .init(String(localized: "Tell \(name)'s doctor"), String(localized: "Contact the doctor within 24 hours about it.")),
                            .init(String(localized: "If \(name) faints, go to the hospital now"), String(localized: "Call \(ambulanceNumber) or go to the nearest emergency room.")),
                          ]),
        ]
    }

    static func contactDoctorTips() -> [CareText] {
        (1...3).map { tip in
            CareText(
                text: String(localized: "[Calm tip \(tip) while you contact your doctor. Wording from RSAB doctors]"),
                isApproved: false
            )
        }
    }

    /// Shown as soon as an emergency-tier sign is ticked.
    static func emergencySignPrompt(childName: String) -> CareText {
        CareText(
            text: String(localized: "This can be serious. If \(childName) has it right now, call an ambulance or open Emergency help."),
            isApproved: false
        )
    }

    /// Added to a "No change" result when the parent ticked any sign.
    static func notedSignsPrompt() -> CareText {
        CareText(
            text: String(localized: "Please tell your care team about this, even though the recording shows no change."),
            isApproved: false
        )
    }

    /// A mild sign on an unchanged recording: no call straight away, only if it carries on.
    static func mildSignPrompt(careTeamName: String) -> CareText {
        CareText(
            text: String(localized: "Your doctor will see this at the next visit. If it keeps happening, call \(careTeamName)."),
            isApproved: false
        )
    }

    /// After noting a sign that is still happening: why a recording now is worth it.
    static func recordDuringSigns(childName: String) -> CareText {
        CareText(
            text: String(localized: "A recording while it's happening helps the doctor most. \(childName) should sit or lie still."),
            isApproved: false
        )
    }

    /// Under the offer to record during signs: when not to wait.
    static func duringSignsGetsWorse() -> CareText {
        CareText(
            text: String(localized: "If it gets worse: fainting, a seizure or hard breathing, call \(ambulanceNumber)."),
            isApproved: false
        )
    }

    /// Closes every result.
    /// Draft, ask RSAB. Shown above `notADiagnosis` on a result.
    static func whatWeCompared(childName: String) -> CareText {
        CareText(
            text: String(localized: "We compared heart rate, rhythm and beat shape with \(childName)'s hospital recording. The app doesn't look for ST changes."),
            isApproved: false
        )
    }

    static func notADiagnosis(childName: String) -> CareText {
        CareText(
            text: String(localized: "This is not a diagnosis. Please show this to \(childName)'s doctor. Using it to start or change medicine elsewhere could lead to the wrong treatment."),
            isApproved: false
        )
    }

    /// Opens the "What to do now" sheet of a result that needs the doctor today.
    static func whatToDoNow(childName: String, careTeamName: String) -> CareText {
        CareText(
            text: String(localized: "Call \(careTeamName) today and tell them about \(childName)'s recording. It has been saved for them."),
            isApproved: false
        )
    }

    /// The way to Emergency help from the "What to do now" sheet.
    static func whatToDoNowEmergency(childName: String) -> CareText {
        CareText(
            text: String(localized: "If \(childName) looks unwell right now, don't wait for a call back."),
            isApproved: false
        )
    }

    // MARK: Urgency and findings (all drafts)

    /// The findings sentences below share one approval.
    nonisolated static let findingsWordingApproved = false

    nonisolated static func urgencyTitle(_ level: UrgencyLevel) -> CareText {
        let text = switch level {
        case .asUsual: String(localized: "Same as usual")
        case .contactDoctor: String(localized: "Contact your doctor today")
        case .getHelpNow: String(localized: "Get help now")
        }
        return CareText(text: text, isApproved: false)
    }

    nonisolated static func urgencyDetail(_ level: UrgencyLevel) -> CareText {
        let text = switch level {
        case .asUsual: String(localized: "This recording is saved for your doctor.")
        case .contactDoctor: String(localized: "Call the clinic today and tell them about this recording.")
        case .getHelpNow: String(localized: "Call \(ambulanceNumber) or go to the nearest hospital now.")
        }
        return CareText(text: text, isApproved: false)
    }

    /// `start` and `end` are m:ss.
    nonisolated static func findingsOneSegment(childName: String, start: String, end: String, faster: Bool) -> CareText {
        let text = faster
            ? String(localized: "Between \(start) and \(end), the heartbeat was faster than \(childName)'s usual range.")
            : String(localized: "Between \(start) and \(end), the heartbeat was slower than \(childName)'s usual range.")
        return CareText(text: text, isApproved: findingsWordingApproved)
    }

    nonisolated static func findingsSeveralSegments(childName: String, start: String, end: String, faster: Bool, more: Int) -> CareText {
        let first = findingsOneSegment(childName: childName, start: start, end: end, faster: faster).text.dropLast()
        let text = more == 1
            ? String(localized: "\(String(first)), and 1 more time.")
            : String(localized: "\(String(first)), and \(more) more times.")
        return CareText(text: text, isApproved: findingsWordingApproved)
    }

    nonisolated static func findingsThroughout(childName: String, faster: Bool) -> CareText {
        let text = faster
            ? String(localized: "Throughout the recording, the heartbeat was faster than \(childName)'s usual range.")
            : String(localized: "Throughout the recording, the heartbeat was slower than \(childName)'s usual range.")
        return CareText(text: text, isApproved: findingsWordingApproved)
    }

    nonisolated static func findingsStayedInRange(childName: String) -> CareText {
        CareText(text: String(localized: "The heartbeat stayed in \(childName)'s usual range for the whole recording."), isApproved: findingsWordingApproved)
    }

    nonisolated static func findingsShapeDifferent(childName: String) -> CareText {
        CareText(text: String(localized: "The heartbeat's rhythm or shape was different from \(childName)'s hospital recording."), isApproved: findingsWordingApproved)
    }

    nonisolated static func findingsCompared(childName: String) -> CareText {
        CareText(text: String(localized: "We compared this recording with \(childName)'s hospital recording."), isApproved: findingsWordingApproved)
    }
}

/// One situation on Get Help, with numbered steps. Draft until `CareContent.firstAidApproved`.
struct FirstAidGuide: Identifiable {
    enum Kind: String { case notResponding, weak, racing }

    struct Step: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        init(_ title: String, _ detail: String) { self.title = title; self.detail = detail }
    }

    let kind: Kind
    let title: String
    let detail: String
    let symbol: String
    let steps: [Step]
    var id: Kind { kind }
}
