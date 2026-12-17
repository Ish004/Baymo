import SwiftUI
import UIKit

/// Listening to the parent: the live transcript and Stop, then "Reading what you said…" while the parser fills the draft.
/// The sound is never kept; only the final transcript is handed back. Cancel stays in reach the whole time.
struct ListeningSheet: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let speech: SpeechCapture
    /// The start the note flow opened with. On a past day, a clock time the parent says falls on that day.
    let presetStart: Date?
    /// The final transcript and what was understood from it.
    let onHeard: (String, DiaryDraft) -> Void

    @State private var phase = Phase.starting
    /// Bumped by Try again, which starts listening afresh.
    @State private var attempt = 0
    /// Stop's work: the last words, then reading them. Cancelled when the sheet closes, so nothing is filled in after.
    @State private var reading: Task<Void, Never>?

    private enum Phase {
        case starting
        case listening
        case reading
        case nothingHeard
        case microphoneOff
        case failed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(20)
                    .frame(minHeight: 240, alignment: .topLeading)
                    .background(Color.baymoBackground, in: .rect(cornerRadius: 26))
                    .padding(16)
            }
            .background { BaymoJournalBackground() }
            .actionBar { actions }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Also while reading: the parent can always go back to the signs and Emergency help.
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("listening.cancel")
                }
            }
        }
        .presentationDetents([.large])
        .task(id: attempt) { await listen() }
        // However the sheet closes, the microphone goes off and what was being read is dropped.
        .onDisappear {
            reading?.cancel()
            speech.cancel()
        }
    }

    private var title: LocalizedStringKey {
        switch phase {
        case .starting: "Getting ready…"
        case .listening: "Listening…"
        case .reading: "Reading what you said…"
        case .nothingHeard, .microphoneOff, .failed: "Say what's happening"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .starting:
            if let progress = speech.downloadProgress {
                ProgressView(value: progress) {
                    Text("Getting English speech ready…")
                } currentValueLabel: {
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        case .listening, .reading:
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "waveform")
                    .font(.largeTitle)
                    .foregroundStyle(.tint)
                    .symbolEffect(.variableColor.iterative, isActive: phase == .listening)
                    .accessibilityHidden(true)
                if speech.liveText.isEmpty {
                    Text("Say what's happening, when it started and what \(store.child.firstName) was doing.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                } else {
                    Text(speech.liveText)
                        .font(.title3)
                        .accessibilityIdentifier("listening.transcript")
                }
                if phase == .reading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
        case .nothingHeard:
            Label("Nothing was heard. Try again, or tick the signs.", systemImage: "ear.trianglebadge.exclamationmark")
        case .microphoneOff:
            Label("Microphone access is off. You can type instead.", systemImage: "mic.slash")
                .accessibilityIdentifier("listening.microphoneOff")
        case .failed:
            Label("Can't listen right now. You can tick the signs and type instead.", systemImage: "mic.slash")
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch phase {
        case .starting, .reading:
            EmptyView()
        case .listening:
            Button {
                reading = Task { await finish() }
            } label: {
                Label("Stop", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("listening.stop")
        case .nothingHeard:
            Button {
                attempt += 1
            } label: {
                Label("Try again", systemImage: "mic.fill").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            Button("Tick the Signs Instead") { dismiss() }
                .buttonStyle(.borderless)
        case .microphoneOff:
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Label("Open Settings", systemImage: "gear").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("listening.settings")
            Button("Type Instead") { dismiss() }
                .buttonStyle(.borderless)
        case .failed:
            Button {
                dismiss()
            } label: {
                Text("Tick the signs instead").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
        }
    }

    private func listen() async {
        phase = .starting
        speech.sampleText = DiaryParsers.sampleVoiceNote(childName: store.child.firstName)
        do {
            try await speech.start()
            // The sheet closed while the microphone was getting ready.
            if Task.isCancelled {
                speech.cancel()
                return
            }
            phase = .listening
        } catch SpeechCapture.Failure.microphoneOff {
            phase = .microphoneOff
        } catch {
            phase = .failed
        }
    }

    /// Reads the transcript. The on-device model gets a few seconds before the keyword parser takes over.
    private func finish() async {
        guard phase == .listening else { return }
        phase = .reading
        let text = await speech.stop()
        guard !Task.isCancelled else { return }
        guard !text.isEmpty else {
            phase = .nothingHeard
            return
        }
        let now = NoteSignDraft.parsingNow(presetStart: presetStart, now: .now)
        let draft = await DiaryParsers.best().parse(text, now: now)
        // Cancelled while reading: the parent went back to the form, so it isn't changed behind them.
        guard !Task.isCancelled else { return }
        onHeard(text, draft)
        dismiss()
    }
}

/// The microphone at the top of "What's happening?". Hidden when speech can't be used on this phone.
struct SpeakButton: View {
    let speech: SpeechCapture
    let onSpeak: () -> Void

    var body: some View {
        switch speech.availability {
        case .available:
            button(action: onSpeak)
        case .needsDownload:
            VStack(alignment: .leading, spacing: 6) {
                if let progress = speech.downloadProgress {
                    // Spec §4.4: while the model downloads, the button shows progress.
                    Button {} label: {
                        Label {
                            Text("Getting English speech ready… \(progress, format: .percent.precision(.fractionLength(0)))")
                        } icon: {
                            ProgressRing(progress: progress)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .wideButton()
                    .disabled(true)
                    .accessibilityIdentifier("noteSign.speakDownloading")
                } else {
                    button { Task { await speech.download() } }
                    (speech.downloadFailed
                        ? Text("The download didn't finish. Check the internet and try again.")
                        : Text("English speech downloads to the phone first, once."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        case .unavailable:
            EmptyView()
        }
    }

    private func button(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("Say what's happening", systemImage: "mic.fill")
                .frame(maxWidth: .infinity)
        }
        .wideButton()
        .accessibilityIdentifier("noteSign.speak")
    }
}

/// A small ring that fills from 0 to 1.
private struct ProgressRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(.tint.opacity(0.25), lineWidth: 3)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}

/// At the top of both steps once the parent spoke: Get help now when it sounds like an emergency, then the caption.
struct SpokenNoteHeader: View {
    let isSpoken: Bool
    let getsHelpNow: Bool
    let onEmergency: () -> Void

    var body: some View {
        if getsHelpNow {
            GetHelpNowBanner(onEmergency: onEmergency)
                .transition(.opacity)
        }
        if isSpoken {
            Label("Filled in from what you said. Check before saving.", systemImage: "waveform")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("noteSign.spokenCaption")
        }
    }
}

/// Spec §4.4: shown as soon as a spoken note has an emergency sign that isn't over, before Save.
struct GetHelpNowBanner: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.openURL) private var openURL
    let onEmergency: () -> Void

    var body: some View {
        let title = CareContent.urgencyTitle(.getHelpNow)
        let prompt = CareContent.emergencySignPrompt(childName: store.child.firstName)
        VStack(alignment: .leading, spacing: 12) {
            Label(title.text, systemImage: "exclamationmark.triangle.fill")
                .font(.title3.bold())
                .foregroundStyle(.red)
            Text(prompt.text)
                .fixedSize(horizontal: false, vertical: true)
            if !title.isApproved || !prompt.isApproved {
                DraftBadge()
            }
            HStack(spacing: 10) {
                Button {
                    if let url = URL(string: "tel:\(CareContent.ambulanceNumber)") {
                        openURL(url)
                    }
                } label: {
                    Label("Call \(CareContent.ambulanceNumber)", systemImage: "phone.fill")
                        .frame(maxWidth: .infinity)
                }
                .wideProminentButton(tint: .baymoEmergencyButton)
                .accessibilityIdentifier("noteSign.callAmbulance")
                Button(action: onEmergency) {
                    Text("Emergency help").frame(maxWidth: .infinity)
                }
                .wideButton()
                .tint(.red)
                .accessibilityIdentifier("noteSign.emergencyHelp")
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.08), in: .rect(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.red.opacity(0.6), lineWidth: 2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("noteSign.getHelpNow")
    }
}
