import Foundation
import Speech

/// Whether "What's happening?" shows the microphone, and what a tap on it does. English only: Apple's on-device
/// transcriber doesn't speak Indonesian.
nonisolated enum VoiceAvailability: Equatable {
    /// A tap starts listening.
    case available
    /// English is supported but its speech model isn't on the phone yet. A tap downloads it, with progress.
    case needsDownload
    /// No microphone button.
    case unavailable

    static func decide(appLanguage: String, supportedLocales: [Locale], installedLocales: [Locale], sampleMode: Bool) -> VoiceAvailability {
        if sampleMode { return .available }
        guard appLanguage.lowercased().hasPrefix("en") else { return .unavailable }
        let english = supportedLocales.filter(isEnglish)
        if english.contains(where: { supported in installedLocales.contains { same($0, supported) } }) {
            return .available
        }
        return english.isEmpty ? .unavailable : .needsDownload
    }

    /// The English locale to listen in: an installed one first, the phone's own English next, then US English.
    static func englishLocale(preferred: Locale, supportedLocales: [Locale], installedLocales: [Locale]) -> Locale? {
        let english = supportedLocales.filter(isEnglish)
        let installed = english.filter { supported in installedLocales.contains { same($0, supported) } }
        let usEnglish = Locale(identifier: "en_US")
        for candidates in [installed, english] {
            if let match = candidates.first(where: { same($0, preferred) })
                ?? candidates.first(where: { same($0, usEnglish) })
                ?? candidates.first {
                return match
            }
        }
        return nil
    }

    /// Reads the app's language and the transcriber's locales on this phone.
    static func current(sampleMode: Bool) async -> VoiceAvailability {
        if sampleMode { return .available }
        guard SpeechTranscriber.isAvailable else { return .unavailable }
        return decide(
            appLanguage: Bundle.main.preferredLocalizations.first ?? "",
            supportedLocales: await SpeechTranscriber.supportedLocales,
            installedLocales: await SpeechTranscriber.installedLocales,
            sampleMode: false
        )
    }

    /// The locale `SpeechCapture` listens in on this phone, or nil when there is no English.
    static func transcriptionLocale() async -> Locale? {
        englishLocale(
            preferred: .current,
            supportedLocales: await SpeechTranscriber.supportedLocales,
            installedLocales: await SpeechTranscriber.installedLocales
        )
    }

    private static func isEnglish(_ locale: Locale) -> Bool {
        locale.language.languageCode == .english
    }

    /// "en_US" and "en-US" are the same locale.
    private static func same(_ a: Locale, _ b: Locale) -> Bool {
        a.identifier(.bcp47) == b.identifier(.bcp47)
    }
}
