import Foundation

/// User settings kept with the profile, including unfinished onboarding.
/// Transport for the external vest. `onPhone` is decode-only compatibility for older archives.
nonisolated enum VestLinkChoice: String, Codable, Sendable {
    case onPhone, wifi, bluetooth
}

nonisolated struct AppPreferences: Codable, Equatable, Sendable {
    var remindersEnabled = false
    /// Optional for archives saved before the external simulator was introduced.
    var externalSimulatorEnabled: Bool?
    /// Optional so archives saved before Bluetooth keep their Wi-Fi choice.
    var vestLink: VestLinkChoice?

    var resolvedVestLink: VestLinkChoice {
        if let vestLink { return vestLink == .onPhone ? .bluetooth : vestLink }
        return externalSimulatorEnabled == true ? .wifi : .bluetooth
    }
    var journalReminderMinutes: Int?
    var journalRemindersEnabled: Bool?
    var journalBannerDismissedOn: Date?
    /// Baymo is light unless the parent turns this on, whatever the iPhone's own setting.
    var darkMode: Bool?
    var dismissedFollowUpRecordingID: UUID?
    var privacyAcceptedAt: Date?
    var setupStep = 0
    /// Named page keeps the redesigned onboarding resumable; nil migrates the older step index.
    var onboardingPage: String?
    var emergencyContactName = ""
    var emergencyContactPhone = ""
    /// A separate optional doctor name; older profiles only stored the hospital/care-team label.
    var careDoctorName: String?
    var testRecordingSeconds = 30
    var demoResult: DemoResultChoice?
    /// Explicit local demo opt-in, never inferred from the child’s name.
    var simulatorDemoEnabled: Bool?
    /// One-phone demo: the vest is simulated on this phone, with no Bluetooth or second phone.
    var onPhoneVestDemo: Bool?
    /// Shows the team's testing tools in Profile. Off for parents.
    var showsTeamTools: Bool?
    /// Facilitator-only live Bluetooth log. Optional so older profiles still decode.
    var vestDebugEnabled: Bool?
    var activityTemplates: [ActivityTemplate]?
    var customActivities: [String]?
    var hiddenActivities: [String]?
    /// Read older catalogs without restoring the removed Quick activities interface.
    var favoriteActivities: [String]?
    /// Clinic link fields. Optional so archives saved before linking still decode.
    var clinicSex: String?
    var clinicNickname: String?
    var clinicSetupNotes: String?
    var clinicConditionText: String?
    /// The child's doctor, shown in Profile. Optional so older archives still decode.
    var clinicDoctorName: String?
    var clinicRecordWhenSymptoms: Bool?
    var clinicLinked: Bool?
    /// Exclusive cursor for the next sync. Nil sends the whole history.
    var clinicSendCursor: Date?

    var isClinicLinked: Bool { clinicLinked == true }

    func conditionTitle(fallback: String) -> String {
        let text = clinicConditionText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? fallback : text
    }

    var savedCustomActivities: [String] {
        if let customActivities { return customActivities }
        // The Log activity presets (DailyActivityPicker.groups). Kept here because preferences aren't main-actor.
        let presets = Set(["Wake up", "Breakfast", "School", "Morning sunlight", "Snack", "Lunch", "Homework",
                           "Play outside", "Sport", "Run", "Swim", "Bike ride", "Nap", "Music Lesson",
                           "Dinner", "Bath", "Reading", "Screen time", "Sleep", "Medicine"].map { $0.lowercased() })
        return (favoriteActivities ?? []).filter { !presets.contains($0.lowercased()) }
    }
}

nonisolated enum RecordingOrigin: String, Codable, Sendable {
    case simulated, imported, device, unknown

    var title: String {
        switch self {
        case .simulated: String(localized: "Test recording")
        case .imported: String(localized: "Imported ECG")
        case .device: String(localized: "Device recording")
        case .unknown: String(localized: "ECG recording")
        }
    }
}

nonisolated enum DiaryEntryKind: String, Codable, Sendable {
    case symptom, journal, activity
}
