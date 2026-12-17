import SwiftUI

struct AnalysisStatusCard: View {
    @Environment(DemoStore.self) private var store
    let entry: RecordingEntry
    @State private var error: String?
    private var attempts: [ECGAnalysisAttempt] { store.analyses(for: entry.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.hasDemoResult(for: entry) {
                Label("Demo result", systemImage: "testtube.2")
                    .foregroundStyle(.tint).font(.headline)
                Text("Scripted result using a generated demo baseline. No ML analysis or patient assessment was performed.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Label("ECG analysis", systemImage: "waveform.path.ecg").font(.headline)
            if let latest = attempts.first {
                HStack {
                    if latest.state.isActive { ProgressView() }
                    Text(latest.engineVersion?.model == "demo-fixture/1" ? "Demo completed" : latest.state.title).font(.subheadline.bold()).accessibilityIdentifier("analysis.state")
                }
                if let detail = latest.detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                if let output = latest.output {
                    Text(latest.engineVersion?.model == "demo-fixture/1" ? "Demo: \(output.comparison.title)" : output.comparison.title).font(.subheadline)
                    Text("A comparison with the reference ECG is not a diagnosis.").font(.footnote).foregroundStyle(.secondary)
                    if latest.engineVersion?.model == "ecg_crnn_I-II-V1_arrhythmia_C_group3" {
                        Text("First minute only. Later minutes are not part of this result.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if let version = latest.baselineVersion { Text("Baseline version \(version)").font(.caption).foregroundStyle(.secondary) }
                if latest.engineVersion?.model != "demo-fixture/1", latest.baselineID != store.activeBaselineID {
                    Text("The active baseline has changed. This attempt keeps its original reference.").font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Text("Not requested").foregroundStyle(.secondary).accessibilityIdentifier("analysis.state")
                Text("The saved ECG can be processed without recording it again.").font(.subheadline).foregroundStyle(.secondary)
            }
            if attempts.first?.state.isActive == true {
                Button("Cancel analysis") { store.cancelAnalysis(for: entry.id) }.accessibilityIdentifier("analysis.cancel")
            } else {
                Button(attempts.isEmpty ? "Request analysis" : "Reprocess saved ECG", systemImage: "arrow.clockwise") {
                    do { try store.requestAnalysis(for: entry.id) } catch { self.error = error.localizedDescription }
                }.disabled(store.storageProblem != nil).accessibilityIdentifier("analysis.retry")
            }
            if !attempts.isEmpty {
                NavigationLink("Analysis attempts (\(attempts.count))") { AnalysisAttemptsView(recordingID: entry.id) }
                    .accessibilityIdentifier("analysis.attempts")
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        }.card(cornerRadius: 26)
    }
}

struct AnalysisAttemptsView: View {
    @Environment(DemoStore.self) private var store
    let recordingID: UUID
    var body: some View {
        List {
            ForEach(store.analyses(for: recordingID)) { attempt in
                Section {
                    Text(attempt.engineVersion?.model == "demo-fixture/1" ? "Demo completed" : attempt.state.title).font(.headline)
                    LabeledContent("Requested", value: attempt.requestedAt.formatted(date: .abbreviated, time: .standard))
                    LabeledContent("Baseline", value: attempt.baselineVersion.map { "Version \($0)" } ?? "Not selected")
                    if let version = attempt.engineVersion {
                        LabeledContent("Model", value: version.model)
                        LabeledContent("Signal preparation", value: version.preprocessing)
                    }
                    if let detail = attempt.detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                    if let output = attempt.output {
                        Text(output.comparison.title)
                        if attempt.engineVersion?.model == "ecg_crnn_I-II-V1_arrhythmia_C_group3" {
                            Text("First minute only. Later minutes are not part of this result.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.screenBackground().navigationTitle("Analysis attempts").navigationBarTitleDisplayMode(.inline)
    }
}

struct AnalysisLibraryView: View {
    @Environment(DemoStore.self) private var store
    @State private var error: String?
    @State private var confirmAll = false
    var body: some View {
        List {
            Section {
                NavigationLink { PatientBaselineView() } label: {
                    LabeledContent("Active baseline", value: store.activeBaseline.map { "Version \($0.version)" } ?? "Not selected")
                }
                Text(store.analysisEngine == nil
                     ? "A model is not connected yet. Requests check the saved inputs and report what is missing; they do not produce a clinical result."
                     : "First minute only. Analysis compares the first six 10-second windows of leads I, II, and V1 with the selected baseline, and does not use the rest of a longer recording. A result is not a diagnosis. The training filter is not applied yet.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Reprocess all saved ECGs", systemImage: "arrow.clockwise") { confirmAll = true }
                    .disabled(store.recordings.isEmpty || store.storageProblem != nil).accessibilityIdentifier("analysis.retryAll")
            }
            Section("Saved ECGs") {
                ForEach(store.recordings) { entry in
                    NavigationLink { RecordingAnalysisView(recordingID: entry.id) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.date, format: .dateTime.day().month().year().hour().minute())
                            Text(store.analyses(for: entry.id).first?.state.title ?? "Not requested")
                                .font(.subheadline).foregroundStyle(.secondary)
                            Text(entry.origin.title).font(.caption).foregroundStyle(.secondary)
                        }
                    }.accessibilityIdentifier("analysis.recording")
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .screenBackground().navigationTitle("Saved ECG analysis").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Reprocess all saved ECGs?", isPresented: $confirmAll, titleVisibility: .visible) {
            Button("Reprocess all") {
                do { try store.requestAnalysisForAllRecordings() } catch { self.error = error.localizedDescription }
            }
        } message: { Text("Each recording gets a new attempt using the active baseline. Existing signals and results are kept. Requests already in progress are not duplicated.") }
    }
}

private struct RecordingAnalysisView: View {
    @Environment(DemoStore.self) private var store
    let recordingID: UUID
    var body: some View {
        ScrollView {
            if let entry = store.recordings.first(where: { $0.id == recordingID }) {
                VStack(spacing: 14) {
                    AnalysisStatusCard(entry: entry)
                    if let channel = store.recording(for: recordingID)?.primaryChannel { ECGStrip(waveform: channel.waveform).card() }
                }.padding()
            }
        }.screenBackground().navigationTitle("ECG analysis").navigationBarTitleDisplayMode(.inline)
    }
}
