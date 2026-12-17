import SwiftUI
import UniformTypeIdentifiers

/// Prototype only. Lets the person running a test session pick what the next attempt shows, open any result
/// straight away and add to History. Opened with a long-press on the Profile footer, the History calendar or setup.
struct FacilitatorPanel: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Each of these replaces the saved data, so it asks first.
    @State private var restart: Restart?
    @State private var isSavingSamples = false
    /// Read when the button is tapped, not on every render.
    @State private var sampleDocuments: [SampleFileDocument] = []
    @State private var saveError: String?
    @State private var isPreviewing = false
    @State private var showsPreview = false
    @State private var previewFlow = RecordingFlow()
    /// What was just added to History.
    @State private var added: String?
    @State private var choosesCheck = false
    /// Home starts the check once this panel has gone, so the two screens don't overlap.
    @State private var startsCheck = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    Button("Start from the first clinic visit", systemImage: "stethoscope") { restart = .firstVisit }
                        .accessibilityIdentifier("facilitator.firstVisit")
                    Button("Skip to Home with the demo child", systemImage: "house") { restart = .demo }
                        .accessibilityIdentifier("facilitator.demo")
                } header: {
                    Text("Start")
                } footer: {
                    Text("The demo child has 3 recordings, so the short Get ready screen shows straight away.")
                }
                Section {
                    Picker(selection: Binding(
                        get: { store.preferences.demoResult ?? .usual },
                        set: { store.preferences.demoResult = $0 }
                    )) {
                        ForEach(DemoResultChoice.allCases) { Text($0.title).tag($0) }
                    } label: {
                        Label("Result", systemImage: "waveform.path.ecg")
                    }
                    .accessibilityIdentifier("facilitator.demoResult")
                    Picker(selection: $store.recordingLength) {
                        ForEach(RecordingLength.allCases) { Text($0.title).tag($0) }
                    } label: {
                        Label("Check length", systemImage: "timer")
                    }
                    .accessibilityIdentifier("facilitator.length")
                    Button("Start a Check Now", systemImage: "play.fill") {
                        startsCheck = true
                        dismiss()
                    }
                    .disabled(!store.hasCompletedSetup)
                    .accessibilityIdentifier("facilitator.startCheck")
                } header: {
                    Text("Next check")
                } footer: {
                    Text("Doctor code 112233 simulates the vest on this phone, so the next check shows this result. Code 123456 uses Vest Simulator on a second phone; pick its result there.")
                }
                Section {
                    resultButton("All Looks Good", scenario: .normal, status: .noChange, id: "usual")
                    resultButton("Changes Detected", scenario: .changeInPart, status: .abnormal, id: "changed")
                    resultButton("Unable to Determine", scenario: .unsure, status: .unsure, id: "unclear")
                } header: {
                    Text("Show a result now")
                } footer: {
                    Text("Opens the result screen with a sample check, without the vest. The check is saved to History.")
                }
                Section {
                    Button("Add a Check", systemImage: "plus.circle") { choosesCheck = true }
                        .accessibilityIdentifier("facilitator.addCheck")
                        .confirmationDialog("Add a check with which result?", isPresented: $choosesCheck, titleVisibility: .visible) {
                            Button("All Looks Good") { addCheck(.noChange) }.accessibilityIdentifier("facilitator.addCheck.usual")
                            Button("Changes Detected") { addCheck(.abnormal) }.accessibilityIdentifier("facilitator.addCheck.changed")
                            Button("Unable to Determine") { addCheck(.unsure) }.accessibilityIdentifier("facilitator.addCheck.unclear")
                        }
                    Button("Add Symptoms", systemImage: "waveform.path.ecg.magnifyingglass") { addSymptoms() }
                        .accessibilityIdentifier("facilitator.addSymptoms")
                    Button("Add an Activity", systemImage: "square.and.pencil") { addActivity() }
                        .accessibilityIdentifier("facilitator.addActivity")
                } header: {
                    Text("Add to History")
                } footer: {
                    Text(added ?? "Each one is added to today, at the current time.")
                        .accessibilityIdentifier("facilitator.addedNote")
                }
                Section {
                    Picker("Scenario", selection: $store.scenario) {
                        ForEach(DemoScenario.allCases) { scenario in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(scenario.title)
                                Text(scenario.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .tag(scenario)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if store.scenario == .looseElectrode {
                        Picker("Electrode", selection: $store.looseElectrode) {
                            ForEach(Electrode.allCases) { electrode in
                                Text("\(electrode.code) · \(electrode.name)").tag(electrode)
                            }
                        }
                    }
                } header: {
                    Text("Scenario")
                } footer: {
                    Text("Each scenario plays once, then the next attempt is Normal again. The simulated vest uses the scenario.")
                }
                ForEach(store.offeredDevices.filter { SourceMode.available(for: $0).count > 1 }) { device in
                    DataSourceSection(device: device)
                }
                Section {
                    Toggle("Show draft badges", isOn: $store.showDraftBadges)
                        .accessibilityIdentifier("facilitator.draftBadges")
                } footer: {
                    Text("Shows \"Draft — not approved by RSAB\" on wording the RSAB has not approved.")
                }
                Section {
                    Toggle("Use a sample voice note", isOn: $store.usesSampleVoiceNote)
                        .accessibilityIdentifier("facilitator.sampleVoiceNote")
                } footer: {
                    Text("The microphone in Note a sign skips listening and hears: \"\(DiaryParsers.sampleVoiceNote(childName: store.child.firstName))\"")
                }
                Section {
                    Button("Save sample files to Files…", systemImage: "square.and.arrow.down") {
                        sampleDocuments = SampleRecording.allCases.compactMap { SampleFileDocument(sample: $0) }
                        isSavingSamples = true
                    }
                        .accessibilityIdentifier("facilitator.saveSamples")
                } header: {
                    Text("Sample files")
                } footer: {
                    Text("Three CSV recordings to pick with Other device. CSV: \"# sampleRate=500\", then columns I, II, V1 (or RA, LA, LL, V1) in mV.")
                }
                Section {
                    Toggle("Recording is due now", isOn: $store.forceDue)
                    Button("Send reminder in 10 s", systemImage: "bell.badge") {
                        let child = store.child
                        let plan = store.plan
                        Task {
                            if await ReminderScheduler.requestPermission() {
                                await ReminderScheduler.scheduleTest(after: 10, child: child, plan: plan)
                            }
                        }
                        dismiss()
                    }
                    Button("Reset the first-3 guide counter", systemImage: "arrow.counterclockwise") {
                        store.completedRecordings = [:]
                    }
                } header: {
                    Text("Home and reminders")
                } footer: {
                    Text("Lock the phone after sending a reminder to see it on the Lock Screen. Resetting the counter shows the full guide again for the next 3 recordings.")
                }
                Section {
                    Toggle("Vest debug", isOn: Binding(
                        get: { store.preferences.vestDebugEnabled == true },
                        set: { store.preferences.vestDebugEnabled = $0 }
                    ))
                    .accessibilityIdentifier("facilitator.vestDebug")
                    if store.preferences.vestDebugEnabled == true {
                        NavigationLink {
                            VestDebugView()
                        } label: {
                            Label("Open vest debug", systemImage: "ladybug")
                        }
                        .accessibilityIdentifier("facilitator.vestDebug.open")
                    }
                } footer: {
                    Text("Shows the live Bluetooth notifies from the connected vest. Turning this off hides the screen and clears the log.")
                }
                Section {
                    if store.preferences.isClinicLinked {
                        LabeledContent("Child id") {
                            Text(store.patientID.uuidString)
                                .font(.caption.monospaced())
                                .multilineTextAlignment(.trailing)
                                .textSelection(.enabled)
                        }
                        LabeledContent("Send cursor", value: clinicCursorText)
                    } else {
                        Text("Not linked.")
                    }
                    Button("Unlink") { store.unlinkClinic() }
                        .disabled(!store.preferences.isClinicLinked)
                        .accessibilityIdentifier("facilitator.unlink")
                    Button("Clear cursor") { store.clearClinicSendCursor() }
                        .disabled(store.preferences.clinicSendCursor == nil)
                        .accessibilityIdentifier("facilitator.clearCursor")
                } header: {
                    Text("Clinic")
                } footer: {
                    Text("Unlink keeps the name, recordings, diary, and send cursor. Clear cursor sends the whole history next time.")
                }
                Section {
                    NavigationLink { ProfileEditor() } label: { Label("Edit profile", systemImage: "person.crop.circle") }
                    NavigationLink { LocalPlanEditor(plan: store.plan, nextVisit: store.nextVisit) } label: { Label("Recording plan", systemImage: "calendar") }
                    NavigationLink { CareContactsView() } label: { Label("Care team contact", systemImage: "stethoscope") }
                    NavigationLink { RecordingSettingsView() } label: { Label("Recording source", systemImage: "sensor.tag.radiowaves.forward") }
                        .accessibilityIdentifier("facilitator.recordingSource")
                    NavigationLink { PatientBaselineView() } label: { Label("Patient baseline", systemImage: "waveform.path.ecg.rectangle") }
                        .accessibilityIdentifier("facilitator.baseline")
                    NavigationLink { AnalysisLibraryView() } label: { Label("Saved ECG analysis", systemImage: "arrow.clockwise") }
                        .accessibilityIdentifier("facilitator.analysis")
                    NavigationLink { PrivacyDataView() } label: { Label("Export data", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("facilitator.data")
                    Toggle("Show team tools in Profile", isOn: Binding(
                        get: { store.preferences.showsTeamTools == true },
                        set: { store.preferences.showsTeamTools = $0 }
                    ))
                } header: {
                    Text("Team tools")
                } footer: {
                    Text("Kept out of the parent's Profile: the doctor sets the profile and plan, and these are for testing.")
                }
                Section("Demo") {
                    LabeledContent("Doctor PIN", value: store.doctorPIN)
                    NavigationLink {
                        DoctorAccessView()
                    } label: {
                        Label("Doctor access", systemImage: "lock.fill")
                    }
                    .accessibilityIdentifier("facilitator.doctorAccess")
                    Button("Preview this scenario", systemImage: "waveform.path.ecg") {
                        Task { await previewSelectedScenario() }
                    }
                    .disabled(isPreviewing)
                    .accessibilityIdentifier("facilitator.preview")
                    Button("Reset demo data", role: .destructive) { restart = .resetDemo }
                }
            }
            .disabled(isPreviewing)
            .sensoryFeedback(.success, trigger: added)
            .navigationTitle("Facilitator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileExporter(
                isPresented: $isSavingSamples,
                documents: sampleDocuments,
                contentType: .commaSeparatedText
            ) { result in
                if case .failure(let error) = result { saveError = error.localizedDescription }
            }
            .alert("Can't save the files", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK") {}
            } message: {
                Text(saveError ?? "")
            }
            .fullScreenCover(isPresented: $showsPreview) {
                RecordingFlowView(flow: previewFlow)
            }
            .confirmationDialog(
                restart?.title ?? Text(verbatim: ""),
                isPresented: Binding(get: { restart != nil }, set: { if !$0 { restart = nil } }),
                titleVisibility: .visible,
                presenting: restart
            ) { choice in
                Button(role: .destructive) {
                    dismiss()
                    store.reset(to: choice.start)
                } label: {
                    choice.confirmTitle
                }
                .accessibilityIdentifier("facilitator.confirm")
            } message: { choice in
                choice.message
            }
        }
        .onDisappear { if startsCheck { store.pendingRecordingStart = true } }
    }

    private func resultButton(_ title: LocalizedStringKey, scenario: DemoScenario, status: RecordingStatus, id: String) -> some View {
        Button(title, systemImage: "doc.text.magnifyingglass") {
            Task { await openResult(scenario: scenario, status: status) }
        }
        .accessibilityIdentifier("facilitator.show.\(id)")
    }

    /// The same saved check a real one makes, with the chosen outcome, then its result screen.
    private func openResult(scenario: DemoScenario, status: RecordingStatus) async {
        guard !isPreviewing else { return }
        isPreviewing = true
        defer { isPreviewing = false }
        let flow = RecordingFlow()
        flow.close = { showsPreview = false }
        let opened = await ResultPreview.openResult(in: store, scenario: scenario, looseElectrode: store.looseElectrode,
                                                    seconds: SimulatedVestSource.shortestRecording, flow: flow, statusOverride: status)
        guard opened else { return }
        previewFlow = flow
        showsPreview = true
    }

    private func addCheck(_ status: RecordingStatus) {
        Task {
            guard !isPreviewing else { return }
            isPreviewing = true
            defer { isPreviewing = false }
            let scenario: DemoScenario = status == .abnormal ? .changeInPart : status == .unsure ? .unsure : .normal
            let opened = await ResultPreview.openResult(in: store, scenario: scenario, looseElectrode: store.looseElectrode,
                                                        seconds: SimulatedVestSource.shortestRecording, flow: RecordingFlow(), statusOverride: status)
            added = opened ? String(localized: "Added a check to today in History.") : String(localized: "That check couldn't be added. Try again.")
        }
    }

    private func addSymptoms() {
        var entry = DiaryEntry(startedAt: .now, wasOngoing: false, loggedAt: .now, signs: [.racingHeart, .tiresQuickly],
                               text: String(localized: "Felt it after playing outside."), isSpoken: false, highlights: [])
        entry.entryKind = .symptom
        store.addDiaryEntry(entry)
        added = String(localized: "Added symptoms to today in History.")
    }

    private func addActivity() {
        var entry = DiaryEntry(startedAt: .now, wasOngoing: false, loggedAt: .now, signs: [], text: "", isSpoken: false, highlights: [])
        entry.entryKind = .activity
        entry.activityTitle = String(localized: "Play outside")
        store.addDiaryEntry(entry)
        added = String(localized: "Added an activity to today in History.")
    }

    private var clinicCursorText: String {
        guard let cursor = store.preferences.clinicSendCursor else { return "Whole history" }
        return cursor.formatted(date: .abbreviated, time: .shortened)
    }

    private func previewSelectedScenario() async {
        guard !isPreviewing else { return }
        isPreviewing = true
        defer { isPreviewing = false }
        let seconds = max(Double(store.recordingSeconds), SimulatedVestSource.shortestRecording)
        let opened = await ResultPreview.openResult(
            in: store,
            scenario: store.scenario,
            looseElectrode: store.looseElectrode,
            seconds: seconds,
            flow: previewFlow
        )
        if opened { showsPreview = true }
    }
}

/// The facilitator's ways to start over. All of them replace the saved data.
private enum Restart {
    case firstVisit
    case demo
    case resetDemo

    var start: DemoStore.StartPoint {
        switch self {
        case .firstVisit: .firstVisit
        case .demo, .resetDemo: .demo
        }
    }

    var title: Text {
        switch self {
        case .firstVisit: Text("Start from the first clinic visit?")
        case .demo: Text("Skip to Home with the demo child?")
        case .resetDemo: Text("Reset demo data?")
        }
    }

    var message: Text {
        switch self {
        case .firstVisit: Text("Saved recordings, the child's details and the settings are cleared, and set-up starts again.")
        case .demo: Text("Saved recordings, the child's details and the settings are replaced with the demo child's.")
        case .resetDemo: Text("New recordings and edits are cleared, and onboarding starts again.")
        }
    }

    var confirmTitle: Text {
        switch self {
        case .firstVisit: Text("Start again")
        case .demo: Text("Use the demo child")
        case .resetDemo: Text("Reset")
        }
    }
}

/// One bundled sample CSV, offered to the Files exporter under its own file name.
struct SampleFileDocument: FileDocument, Identifiable {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    let id: String
    let data: Data

    init?(sample: SampleRecording) {
        guard let url = sample.url(), let data = try? Data(contentsOf: url) else { return nil }
        id = sample.rawValue
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        id = configuration.file.filename ?? "sample"
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let wrapper = FileWrapper(regularFileWithContents: data)
        wrapper.preferredFilename = "\(id).csv"
        return wrapper
    }
}

/// Where one device's recordings come from: the real device, the simulator, or a file.
private struct DataSourceSection: View {
    @Environment(DemoStore.self) private var store
    let device: RecordingDevice

    @State private var showImporter = false
    @State private var loadError: String?

    var body: some View {
        Section {
            Picker("\(device.title) data", selection: mode) {
                ForEach(SourceMode.available(for: device)) { mode in
                    Text(mode.title(for: device)).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("facilitator.source.\(device.rawValue)")
            if store.sourceModes[device] == .file {
                if let file = store.loadedFiles[device] {
                    LabeledContent(file.name) {
                        Text("\(formattedDuration(file.recording.duration)) · \(file.recording.storedLeads.map(\.rawValue).formatted(.list(type: .and)))")
                    }
                } else {
                    Text("No file chosen yet.")
                        .foregroundStyle(.secondary)
                }
                Menu {
                    ForEach(SampleRecording.allCases) { sample in
                        Button(sample.title) {
                            load { try store.useSample(sample, for: device) }
                        }
                    }
                    Button("From Files…", systemImage: "folder") { showImporter = true }
                } label: {
                    Label("Choose a recording", systemImage: "doc.badge.plus")
                }
            }
        } header: {
            Text("\(device.title) data")
        } footer: {
            switch device {
            case .vest:
                Text("Simulated uses the scenario above.")
            case .appleWatch:
                Text("Health reads ECGs recorded on a paired Apple Watch. Simulated uses the scenario above.")
            case .otherDevice:
                Text("Files come from the parent's pick.")
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            load { try store.useFile(at: result.get(), for: device) }
        }
        .alert("Can't read this file", isPresented: hasError) {
            Button("OK") {}
        } message: {
            Text(loadError ?? "")
        }
    }

    private var mode: Binding<SourceMode> {
        Binding(get: { store.sourceModes[device] ?? .simulated }, set: { store.sourceModes[device] = $0 })
    }

    private var hasError: Binding<Bool> {
        Binding(get: { loadError != nil }, set: { if !$0 { loadError = nil } })
    }

    private func load(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            loadError = error.localizedDescription
        }
    }
}
