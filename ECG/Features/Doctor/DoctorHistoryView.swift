import SwiftUI

/// Doctor view of one recording: the reasons, every lead, and what the device said itself.
struct DoctorRecordingDetailView: View {
    @Environment(DemoStore.self) private var store
    let entry: RecordingEntry
    private enum LeadView: Hashable { case leads, overBaseline }
    @State private var leadView = LeadView.leads
    @State private var intervals: BeatIntervals?
    @State private var isPreparing = false
    @State private var sharedFile: SharedFile?
    @State private var exportFailure: String?

    private var recording: ECGRecording? { store.recording(for: entry.id) }

    var body: some View {
        List {
            Section {
                DoctorStatusBadge(status: entry.status)
                LabeledContent("Date", value: entry.date.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Length", value: formattedDuration(entry.duration))
                LabeledContent("Device", value: recording?.deviceModel ?? entry.device.title)
                if let interpretation = recording?.deviceInterpretation {
                    LabeledContent("Device reading", value: interpretation.rhythm.doctorDescription)
                }
                LabeledContent("Heart rate", value: String(localized: "\(entry.heartRate) bpm (baseline \(store.baseline.heartRate))"))
            }
            Section {
                ForEach(entry.reasons, id: \.self) { reason in
                    Label(reason, systemImage: "text.magnifyingglass")
                }
            } header: {
                Text("Model reasons · doctor only")
            } footer: {
                Text("From \(entry.analyzerVersion ?? String(localized: "demo data")), not the final model.")
            }
            intervalsSection
            waveformSection
            if let noted = diaryEntry {
                parentNotedSection(noted)
            } else {
                Section("Signs the parent noticed") {
                    if entry.symptoms.isEmpty {
                        Text("Not answered").foregroundStyle(.secondary)
                    } else {
                        ForEach(Symptom.allCases.filter(entry.symptoms.contains)) { symptom in
                            Label(symptom.title, systemImage: symptom.symbol)
                        }
                    }
                }
            }
            Section("Parent's note") {
                if entry.notes.isEmpty {
                    Text("No note").foregroundStyle(.secondary)
                } else {
                    Text(entry.notes)
                }
            }
        }
        .navigationTitle("Recording")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if recording != nil {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("CSV", action: export)
                        Button("PDF", action: exportPDF)
                    } label: {
                        if isPreparing {
                            ProgressView()
                        } else {
                            Label("Export", systemImage: "square.and.arrow.up")
                        }
                    }
                    .disabled(isPreparing)
                    .accessibilityIdentifier("doctor.exportRecording")
                }
            }
        }
        .task(id: entry.id) {
            intervals = nil
            guard let recording else { return }
            // Beat detection runs again here, so it stays off the main actor and runs once per recording.
            let work = Task.detached(priority: .userInitiated) { BeatIntervals.measure(recording) }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if !Task.isCancelled { intervals = result }
        }
        .exportPresentation(file: $sharedFile, failure: $exportFailure)
    }

    private func export() {
        isPreparing = true
        Task {
            do {
                sharedFile = SharedFile(url: try await RecordingExporter.exportOne(entry, store: store))
            } catch {
                exportFailure = error.localizedDescription
            }
            isPreparing = false
        }
    }

    private func exportPDF() {
        isPreparing = true
        Task {
            do {
                let data = await VisitReportPDF.render(recording: entry, store: store)
                let name = VisitReportPDF.fileName(childName: store.child.name, from: entry.date, to: entry.date)
                sharedFile = SharedFile(url: try await VisitReportPDF.write(data, named: name))
            } catch {
                exportFailure = error.localizedDescription
            }
            isPreparing = false
        }
    }

    /// The diary entry this recording was made for, if any.
    private var diaryEntry: DiaryEntry? {
        entry.diaryEntryID.flatMap { id in store.diary.first { $0.id == id } }
    }

    private var intervalsSection: some View {
        Section {
            HStack(alignment: .top) {
                intervalValue("Heart rate", intervals?.heartRate, unit: "bpm")
                intervalValue("RR", intervals?.rr, unit: "ms")
                intervalValue("PR", intervals?.pr, unit: "ms")
                intervalValue("QRS", intervals?.qrs, unit: "ms")
            }
            .accessibilityElement(children: .combine)
        } header: {
            Text("Intervals")
        } footer: {
            Text("Measured by the app on the average beat. Check on the trace.")
        }
    }

    private func intervalValue(_ title: LocalizedStringKey, _ value: Int?, unit: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value.map(String.init) ?? "—").font(.title3.bold().monospacedDigit())
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func parentNotedSection(_ noted: DiaryEntry) -> some View {
        Section("Parent noted") {
            FlowLayout(spacing: 6) {
                ForEach(noted.orderedSigns) { sign in
                    chip(sign.shortTitle, symbol: sign.symbol, tint: .orange)
                }
                if let activity = noted.activity {
                    chip(activity.title, symbol: activity.symbol, tint: .secondary)
                }
            }
            if !noted.text.isEmpty {
                Text(noted.text)
            }
        }
    }

    private func chip(_ title: String, symbol: String, tint: Color) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(tint == .secondary ? AnyShapeStyle(.secondary) : AnyShapeStyle(tint))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.12), in: .capsule)
    }

    @ViewBuilder
    private var waveformSection: some View {
        if let recording, !recording.stackedLeads.isEmpty {
            Section {
                Picker("Leads", selection: $leadView) {
                    Text("Leads").tag(LeadView.leads)
                    Text("Over baseline").tag(LeadView.overBaseline)
                }
                .pickerStyle(.segmented)
                switch leadView {
                case .leads:
                    LeadStack(recording: recording)
                        .listRowInsets(EdgeInsets())
                case .overBaseline:
                    BeatOverlayGrid(recording: recording, baseline: store.baseline.recording)
                }
            } header: {
                Text("Waveform")
            } footer: {
                if !recording.hasAllLimbLeads {
                    Text("Six limb leads need a vest recording.")
                }
            }
        } else {
            Section("Waveform (demo)") {
                ECGStrip(heartRate: entry.heartRate, irregular: entry.status == .abnormal)
                    .listRowInsets(EdgeInsets())
            }
        }
    }
}
