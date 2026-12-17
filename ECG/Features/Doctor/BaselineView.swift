import SwiftUI

struct BaselineView: View {
    @Environment(DemoStore.self) private var store
    @State private var showNewBaseline = false

    var body: some View {
        List {
            Section("Current baseline") {
                LabeledContent("Recorded", value: store.baseline.recordedAt.formatted(date: .abbreviated, time: .omitted))
                LabeledContent("Where", value: store.baseline.source)
                LabeledContent("Device", value: store.baseline.recording?.deviceModel ?? store.baseline.device.title)
                LabeledContent("Heart rate", value: String(localized: "\(store.baseline.heartRate) bpm"))
            }
            if let channel = store.baseline.recording?.primaryChannel {
                Section("Waveform · lead \(channel.lead.rawValue) (\(store.baseline.device.title))") {
                    ECGStrip(waveform: channel.waveform)
                        .listRowInsets(EdgeInsets())
                }
            } else {
                Section("Waveform (demo)") {
                    ECGStrip(heartRate: store.baseline.heartRate)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                Button("Record new baseline", systemImage: "waveform.path.ecg") { showNewBaseline = true }
            } footer: {
                if store.offeredDevices.contains(.appleWatch) {
                    Text("Children's ECGs change as they grow. Keep or replace the baseline at each visit so home recordings are compared with an up-to-date reference. To test with Apple Watch, record a Watch baseline first.")
                } else {
                    Text("Children's ECGs change as they grow. Keep or replace the baseline at each visit so home recordings are compared with an up-to-date reference.")
                }
            }
        }
        .navigationTitle("Baseline ECG")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showNewBaseline) {
            NavigationStack {
                BaselineRecorderView(useTitle: "Replace baseline", keepTitle: "Keep current baseline") { newBaseline in
                    if let newBaseline { store.baseline = newBaseline }
                    showNewBaseline = false
                }
                .navigationTitle("New baseline")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { showNewBaseline = false }
                    }
                }
            }
        }
    }
}

/// Records a baseline with any device's source, checks it, and lets the doctor keep it.
/// Calls `onFinish` with the new baseline, or nil when the doctor keeps the current one.
struct BaselineRecorderView: View {
    @Environment(DemoStore.self) private var store
    let useTitle: LocalizedStringKey
    var keepTitle: LocalizedStringKey?
    let onFinish: (Baseline?) -> Void

    private enum Phase {
        case ready
        case recording
        case waiting
        case problem(SignalProblem)
        case review(Baseline)
    }

    @State private var phase = Phase.ready
    @State private var device = RecordingDevice.vest
    @State private var progress = 0.0
    @State private var searchStart = Date.now
    @State private var source: (any ECGSource)?
    @State private var isPickingFile = false
    private let vestDemoSeconds = 5

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                switch phase {
                case .ready:
                    ready
                case .recording:
                    recording
                case .waiting:
                    waiting
                case .problem(let problem):
                    self.problem(problem)
                case .review(let candidate):
                    review(candidate)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .actionBar { actions }
        .onAppear { searchStart = .now }
        .csvFilePicker(isPresented: $isPickingFile, onPick: chooseFile)
    }

    private var choosesFile: Bool { store.capabilities(for: device).choosesFile }

    @ViewBuilder
    private var actions: some View {
        switch phase {
        case .ready:
            Button(action: start) {
                readyTitle.frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("baseline.start")
        case .problem:
            if choosesFile {
                Button(action: chooseAnotherFile) {
                    Text("Choose another file").frame(maxWidth: .infinity)
                }
                .wideProminentButton()
                .accessibilityIdentifier("baseline.start")
            } else {
                Button(action: start) {
                    Text("Check again").frame(maxWidth: .infinity)
                }
                .wideProminentButton()
            }
        case .review(let candidate):
            Button {
                onFinish(candidate)
            } label: {
                Text(useTitle).frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("baseline.use")
            if let keepTitle {
                Button {
                    onFinish(nil)
                } label: {
                    Text(keepTitle).frame(maxWidth: .infinity)
                }
                .wideButton()
            }
        case .recording, .waiting:
            EmptyView()
        }
    }

    private var readyTitle: Text {
        switch device {
        case .vest: Text("Start")
        case .appleWatch: Text("Get recording")
        case .otherDevice: Text("Choose file")
        }
    }

    private var ready: some View {
        VStack(spacing: 20) {
            Picker("Device", selection: $device) {
                ForEach(store.offeredDevices) { device in
                    Text(device.title).tag(device)
                }
            }
            .pickerStyle(.segmented)
            Image(systemName: device.symbol)
                .font(.system(size: 56))
                .foregroundStyle(.tint)
                .padding(.top, 12)
            switch device {
            case .vest:
                Text("Fit the vest, make sure the child is lying calm and still, then record for 60 seconds.")
                Text("Demo: records for \(vestDemoSeconds) seconds.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            case .appleWatch:
                Text("Take a 30-second ECG with the ECG app on the watch: band snug, arms resting, a finger from the other hand on the Digital Crown. Then tap Get recording.")
            case .otherDevice:
                Text("Choose the CSV file recorded at the clinic.")
            }
        }
        .multilineTextAlignment(.center)
    }

    private var recording: some View {
        ProgressView(value: progress) {
            Text("Recording baseline…")
        }
        .padding(.top, 40)
        .task {
            guard let control = source as? any ECGRecordingControl else { return }
            do {
                try await control.prepare()
                try await control.startRecording(duration: .seconds(vestDemoSeconds))
            } catch {
                if !Task.isCancelled { phase = .problem(SignalProblem(reason: error.localizedDescription, fix: "")) }
                return
            }
            for second in 1...vestDemoSeconds {
                try? await Task.sleep(for: store.isUITesting ? .milliseconds(200) : .seconds(1))
                if Task.isCancelled { return }
                withAnimation { progress = Double(second) / Double(vestDemoSeconds) }
            }
            phase = .waiting
        }
    }

    private var waiting: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
                .padding(.top, 40)
            Group {
                switch device {
                case .vest: Text("Getting the recording from the vest…")
                case .appleWatch: Text("Waiting for the watch. This can take up to a minute.")
                case .otherDevice: Text("Reading the file…")
                }
            }
            .foregroundStyle(.secondary)
        }
        .task { await fetchBaseline() }
    }

    private func problem(_ problem: SignalProblem) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.bubble.fill")
                .font(.system(size: 48))
                .foregroundStyle(.orange)
                .padding(.top, 24)
            Text(problem.reason)
                .font(.headline)
                .multilineTextAlignment(.center)
            if !problem.fix.isEmpty {
                Text(problem.fix)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func review(_ candidate: Baseline) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New recording")
                .font(.headline)
            if let channel = candidate.recording?.primaryChannel {
                ECGStrip(waveform: channel.waveform)
            } else {
                ECGStrip(heartRate: candidate.heartRate, seconds: 6)
            }
            LabeledContent("Heart rate", value: String(localized: "\(candidate.heartRate) bpm"))
            if store.baseline.heartRate > 0 {
                LabeledContent("Current baseline", value: String(localized: "\(store.baseline.heartRate) bpm"))
            }
        }
    }

    private func start() {
        if choosesFile {
            chooseAnotherFile()
            return
        }
        let source = store.makeSource(for: device)
        self.source = source
        progress = 0
        phase = source.capabilities.controlsRecording ? .recording : .waiting
    }

    /// Asks for a file, or takes the sample the test run was launched with.
    private func chooseAnotherFile() {
        if let url = store.sampleToPick?.url() {
            chooseFile(url)
        } else {
            isPickingFile = true
        }
    }

    /// A picked file goes to the source, then the same fetch runs on it.
    private func chooseFile(_ url: URL) {
        // Any source left from another device is not for this file.
        var source = (self.source as? any ECGFileChoosing) ?? (store.makeSource(for: device) as? any ECGFileChoosing)
        source?.chosenFile = url
        self.source = source
        phase = .waiting
    }

    private func fetchBaseline() async {
        guard let source else { return }
        let recording: ECGRecording?
        var fetchError: (any Error)?
        do {
            try await source.prepare()
            recording = try await source.nextRecording(after: searchStart, timeout: store.fetchTimeout)
        } catch {
            if Task.isCancelled { return }
            fetchError = error
            recording = nil
        }
        if Task.isCancelled { return }
        guard let recording else {
            let fallback: SignalProblem
            switch device {
            case .vest:
                fallback = SignalProblem(reason: String(localized: "No recording from the vest yet. Make sure it's switched on and close to the phone, then try again."), fix: "")
            case .appleWatch:
                fallback = SignalProblem(reason: String(localized: "No new recording from the watch yet. Make sure it finished, keep this phone nearby and unlocked, and check that this app can read ECG data in Health."), fix: "")
            case .otherDevice:
                fallback = SignalLayer.received.problem(for: device, stage: .recording, childName: store.child.firstName, electrodes: [])
            }
            phase = .problem(fallback.explaining(fetchError))
            return
        }
        let quality = await Task.detached(priority: .userInitiated) { RecordingQualityCheck.evaluate(recording) }.value
        guard quality.failedLayer == nil else {
            searchStart = recording.endDate
            switch device {
            case .vest, .appleWatch:
                phase = .problem(SignalProblem(reason: String(localized: "The recording isn't clear enough for a baseline. Record it again, then check again."), fix: ""))
            case .otherDevice:
                phase = .problem((quality.failedLayer ?? .looksLikeECG).problem(
                    for: device,
                    stage: .recording,
                    childName: store.child.firstName,
                    electrodes: quality.looseElectrodes,
                    shortRecording: quality.isTooShort ? quality.duration : nil
                ))
            }
            return
        }
        phase = .review(Baseline(
            recordedAt: recording.startDate,
            heartRate: Int((recording.deviceInterpretation?.heartRate ?? quality.beats.heartRate ?? 0).rounded()),
            source: String(localized: "Clinic visit, \(store.child.careTeamName)"),
            device: device,
            recording: recording
        ))
    }
}
