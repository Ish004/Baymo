import SwiftUI

/// Recording outcome and symptom capture use separate, consistent screens.
struct ResultView: View {
    @Environment(DemoStore.self) private var store
    @Environment(RecordingFlow.self) private var flow
    @State private var showNotes = false
    @State private var showRecording = false
    @State private var returnsHome = false

    private var entry: RecordingEntry? {
        flow.savedEntryID.flatMap { id in store.recordings.first { $0.id == id } }
    }

    var body: some View {
        ScrollView {
            if let entry {
                VStack(alignment: .leading, spacing: 24) {
                    RecordingOutcomeHeader(entry: entry)
                    if entry.status == .notAnalyzed && !store.hasDemoResult(for: entry) {
                        AnalysisStatusCard(entry: entry)
                    }
                    if entry.status == .unsure {
                        retryGuidance
                    } else {
                        if entry.status == .abnormal { changeGuidance }
                        VStack(alignment: .leading, spacing: 10) {
                            Button { showNotes = true } label: {
                                resultRow(entry.notedSymptoms.isEmpty ? "Log Symptoms" : "Review Symptoms",
                                          subtitle: entry.notedSymptoms.isEmpty ? "Log symptoms that happened during the recording" : entry.notedSymptoms.map(\.shortTitle).joined(separator: ", "), symbol: "list.clipboard.fill")
                            }.accessibilityIdentifier("result.addSymptoms")
                            Button { showRecording = true } label: {
                                resultRow(entry.status == .abnormal ? "Where It Looked Different" : "See Full Recording",
                                          subtitle: "The whole check · \(formattedDuration(entry.duration))", symbol: "waveform.path.ecg.rectangle")
                            }.accessibilityIdentifier("result.fullRecording")
                            if entry.status != .abnormal {
                                NextCheckSummary().frame(maxWidth: .infinity).padding(.top, 4)
                            }
                        }
                    }
                    if let linked = entry.diaryEntryID.flatMap({ id in store.diary.first { $0.id == id } }),
                       AfterSaveRoute.route(for: linked) == .emergency {
                        Button { flow.showEmergency = true } label: {
                            resultRow("Get Help", subtitle: CareContent.emergencySignPrompt(childName: store.child.firstName).text, symbol: "cross.case.fill")
                        }.tint(.baymoEmergencyButton).accessibilityIdentifier("result.emergency")
                    }
                }
                .buttonStyle(.plain).padding(.horizontal, 22).padding(.top, entry.status == .abnormal ? 0 : 12).padding(.bottom, 24).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
        }
        .onAppear { vestFlowTrace("Result screen appeared saved=\(entry != nil)") }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                if entry?.status == .unsure {
                    Button { flow.restart() } label: { Text("Try Again").frame(maxWidth: .infinity) }
                        .wideProminentButton().accessibilityIdentifier("result.retry")
                    Button { flow.close() } label: { Text("Back to Today").frame(maxWidth: .infinity) }
                        .wideButton().accessibilityIdentifier("result.done")
                } else {
                    Button { flow.close() } label: { Text("Done").frame(maxWidth: .infinity) }
                        .wideProminentButton().accessibilityIdentifier("result.done")
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
        }
        .background { BaymoClinicalBackground(neutral: entry?.status == .unsure, attention: entry?.status == .abnormal, fillsPage: true) }
        .navigationTitle("Check result")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .onChange(of: entry?.id) { previous, current in
            if previous != nil && current == nil && flow.savedEntryID != nil {
                showRecording = false
                flow.close()
            }
        }
        .sheet(isPresented: $showNotes, onDismiss: {
            if returnsHome { returnsHome = false; flow.close() }
        }) {
            if let entry {
                RecordingNotesEditor(entryID: entry.id, onReturnToday: { returnsHome = true })
            }
        }
        .sheet(isPresented: $showRecording) {
            NavigationStack {
                if let entry {
                    FullSignalView(entry: entry, showsFindings: entry.status == .abnormal)
                        .toolbar(.visible, for: .navigationBar)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Close", systemImage: "xmark") { showRecording = false }
                                    .accessibilityIdentifier("recording.close")
                            }
                        }
                }
            }
        }
    }

    private var retryGuidance: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What to do now").font(.subheadline.weight(.semibold))
            guidanceCard {
                guidanceItem("Try recording again",
                             detail: "Check that the vest is connected and all electrodes are in place before trying again.",
                             symbol: "waveform.path.ecg.rectangle")
                // Information, not a button: every item in this card reads the same way.
                guidanceItem("Contact \(store.child.firstName)'s doctor",
                             detail: "If you still can’t get a clear check, ask \(store.child.firstName)'s doctor for guidance.",
                             symbol: "person.line.dotted.person")
            }
        }
    }

    private var changeGuidance: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What to do now").font(.subheadline.weight(.semibold))
            guidanceCard {
                // The doctors' confirmed time frame for "check with your doctor" (CLAUDE.md §4), the same as the
                // symptom outcome. [Needs doctor check] whether an ECG change keeps it or says "today".
                guidanceItem("Contact \(store.child.firstName)'s doctor within 24 hours",
                             detail: "The doctor can review the recording and decide whether any follow-up is needed.",
                             symbol: "person.line.dotted.person")
                // A changed ECG has its own guidance. Urgent symptom routing remains separate.
                guidanceItem("Watch for warning signs",
                             detail: "Let \(store.child.firstName) rest until you see the doctor. Call emergency services now if \(store.child.firstName) shows any concerning symptoms.",
                             symbol: "exclamationmark.triangle")
            }
        }
    }

    private func guidanceCard<Content: View>(transparent: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 24, content: content)
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(transparent ? Color.clear : .baymoBackground, in: .rect(cornerRadius: 28))
            .overlay { RoundedRectangle(cornerRadius: 28).strokeBorder(Color.secondary.opacity(transparent ? 0.12 : 0), lineWidth: 0.5) }
            .shadow(color: .black.opacity(transparent ? 0 : 0.05), radius: 4, y: 2)
    }

    private func guidanceItem(_ title: String, detail: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.secondary)
            Text(title).font(.subheadline.bold()).foregroundStyle(.primary)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resultRow(_ title: String, subtitle: String, symbol: String) -> some View {
        DetailRow(title: title, subtitle: subtitle, symbol: symbol)
    }
}
