import SwiftUI

struct PatientBaselineView: View {
    @Environment(DemoStore.self) private var store
    @State private var picksFile = false
    @State private var choosesRecording = false
    @State private var candidate: BaselineCandidate?
    @State private var pendingCandidate: BaselineCandidate?
    @State private var importing = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                Text("A reference ECG for \(store.child.firstName.isEmpty ? "this patient" : store.child.firstName)").font(.headline)
                Text("Choose the reference recording that future ECGs should be compared with. Selecting a baseline does not confirm that the ECG is normal.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let active = store.activeBaseline {
                    Label("Active · version \(active.version)", systemImage: "checkmark.circle.fill").foregroundStyle(.tint)
                        .accessibilityIdentifier("baseline.active")
                    Text(active.title)
                    Text(active.origin.title).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("No active baseline").foregroundStyle(.secondary).accessibilityIdentifier("baseline.empty")
                }
            }
            Section {
                Button("Choose saved ECG", systemImage: "waveform.path.ecg") { choosesRecording = true }
                    .disabled(store.recordings.isEmpty || importing).accessibilityIdentifier("baseline.choose")
                Button(importing ? "Importing…" : "Import baseline CSV", systemImage: "square.and.arrow.down") {
                    if let url = store.sampleToPick?.url() { importFile(url) } else { picksFile = true }
                }.disabled(importing).accessibilityIdentifier("baseline.import")
            } footer: { Text("Each addition creates a new version. Existing analyses keep the baseline version they used.") }
            Section("Versions") {
                ForEach(store.baselineVersions.sorted { $0.version > $1.version }) { version in
                    NavigationLink { BaselineVersionDetail(version: version) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Version \(version.version) · \(version.title)")
                                if version.id == store.activeBaselineID { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                            }
                            Text(version.createdAt, format: .dateTime.day().month().year().hour().minute()).font(.caption).foregroundStyle(.secondary)
                            Text(version.origin.title).font(.caption).foregroundStyle(.secondary)
                        }
                    }.accessibilityIdentifier("baseline.version.\(version.version)")
                }
            }
            if store.activeBaseline != nil {
                Button("Clear active selection") {
                    do { try store.selectBaseline(nil) } catch { self.error = error.localizedDescription }
                }.accessibilityIdentifier("baseline.clear")
            }
        }
        .screenBackground().navigationTitle("Patient baseline").navigationBarTitleDisplayMode(.inline)
        .csvFilePicker(isPresented: $picksFile, onPick: importFile)
        .sheet(isPresented: $choosesRecording, onDismiss: { candidate = pendingCandidate; pendingCandidate = nil }) {
            NavigationStack {
                List(store.recordings) { entry in
                    Button {
                        guard let signal = store.recording(for: entry.id) else { error = AnalysisWorkflowError.recordingMissing.localizedDescription; return }
                        pendingCandidate = BaselineCandidate(recording: signal, sourceRecordingID: entry.id, source: "Saved ECG", title: "Reference ECG")
                        choosesRecording = false
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.date, format: .dateTime.day().month().hour().minute())
                            Text("\(entry.origin.title) · \(formattedDuration(entry.duration))").font(.caption).foregroundStyle(.secondary)
                        }
                    }.accessibilityIdentifier("baseline.pickRecording")
                }
                .screenBackground().navigationTitle("Choose an ECG").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosesRecording = false } } }
            }
        }
        .sheet(item: $candidate) { candidate in BaselinePreview(candidate: candidate) }
        .alert("Baseline couldn't be updated", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func importFile(_ url: URL) {
        importing = true
        Task {
            defer { importing = false }
            do {
                let source = ChosenFileECGSource(file: url)
                try await source.prepare()
                guard var signal = try await source.nextRecording(after: .distantPast, timeout: .seconds(1)) else {
                    throw AnalysisWorkflowError.recordingMissing
                }
                try ECGSignalIntegrity.validate(signal)
                if signal.origin != .simulated { signal.origin = .imported }
                candidate = BaselineCandidate(recording: signal, source: url.lastPathComponent, title: "Reference ECG")
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct BaselineCandidate: Identifiable {
    let id = UUID()
    let recording: ECGRecording
    var sourceRecordingID: UUID?
    let source: String
    let title: String
}

private struct BaselinePreview: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let candidate: BaselineCandidate
    @State private var title = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Patient", value: store.child.name)
                    TextField("Reference name", text: $title).accessibilityIdentifier("baseline.name")
                    Text(candidate.source).font(.caption).foregroundStyle(.secondary)
                    Text((candidate.recording.origin ?? .unknown).title).foregroundStyle(.tint)
                    Text("Use this ECG as the active reference for future analysis requests. Previous versions and analysis attempts will be kept.")
                }
                Section("Reference signal") { BaselineSignalSummary(recording: candidate.recording) }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .screenBackground().navigationTitle("Add baseline").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use as baseline") {
                        do {
                            try store.addBaseline(recording: candidate.recording, title: title,
                                source: candidate.source, sourceRecordingID: candidate.sourceRecordingID)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }.accessibilityIdentifier("baseline.save")
                }
            }.onAppear { title = candidate.title }
        }
    }
}

private struct BaselineSignalSummary: View {
    let recording: ECGRecording
    var body: some View {
        LabeledContent("Recorded", value: recording.startDate.formatted(date: .abbreviated, time: .shortened))
        LabeledContent("Duration", value: formattedDuration(recording.duration))
        LabeledContent("Leads", value: recording.storedLeads.map(\.rawValue).joined(separator: ", "))
        if let channel = recording.primaryChannel {
            LabeledContent("Sample rate", value: "\(channel.waveform.sampleRate.formatted()) Hz")
            ECGStrip(waveform: channel.waveform)
        }
    }
}

private struct BaselineVersionDetail: View {
    @Environment(DemoStore.self) private var store
    let version: PatientBaselineVersion
    @State private var error: String?
    var body: some View {
        Form {
            Section {
                Text(version.title).font(.headline)
                Text(version.origin.title).foregroundStyle(.tint)
                Text(version.sourceDescription).foregroundStyle(.secondary)
                LabeledContent("Added", value: version.createdAt.formatted(date: .abbreviated, time: .shortened))
            }
            Section("Reference signal") { BaselineSignalSummary(recording: version.recording) }
            Section {
                Button(version.id == store.activeBaselineID ? "Active baseline" : "Use this version") {
                    do { try store.selectBaseline(version.id) } catch { self.error = error.localizedDescription }
                }.disabled(version.id == store.activeBaselineID).accessibilityIdentifier("baseline.activate")
            } footer: { Text("A baseline keeps its own copy of the signal, including when the original History entry is deleted. Delete all data in Privacy & data removes every baseline version too.") }
            if let error { Text(error).foregroundStyle(.red) }
        }.screenBackground().navigationTitle("Baseline · v\(version.version)").navigationBarTitleDisplayMode(.inline)
    }
}
