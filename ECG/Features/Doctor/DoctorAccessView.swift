import SwiftUI

/// Doctor access inside the parent's app: clinic PIN, then the doctor screen.
/// Exiting asks the doctor to hand the phone back, then returns to Home.
struct DoctorAccessView: View {
    @Environment(\.returnHome) private var returnHome
    @State private var isUnlocked = false
    @State private var showHandBack = false

    var body: some View {
        Group {
            if isUnlocked {
                DoctorScreen { showHandBack = true }
            } else {
                ScrollView {
                    PINPadView { isUnlocked = true }
                }
                .screenBackground()
            }
        }
        .navigationTitle(isUnlocked ? Text("Doctor") : Text("Doctor access"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isUnlocked)
        .fullScreenCover(isPresented: $showHandBack) {
            HandOverView(
                symbol: "hand.raised.fill",
                title: "Please hand the phone back to the parent",
                message: "Doctor mode is closed. Any changes are saved.",
                buttonTitle: "Done",
                buttonIdentifier: "handback.done"
            ) {
                showHandBack = false
                isUnlocked = false
                returnHome()
            }
        }
    }
}

/// The doctor's home: a since-last-visit summary, the rows, and the doctor's actions.
private struct DoctorScreen: View {
    @Environment(DemoStore.self) private var store
    let onExit: () -> Void
    @State private var isPreparing = false
    @State private var sharedFile: SharedFile?
    @State private var exportFailure: String?
    @State private var confirmsNewVisit = false
    @State private var editsPlan = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.child.name)
                        .font(.title2.bold())
                    Text("\(store.child.age) years · \(store.child.condition.title)")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                summaryCard
                VStack(spacing: 0) {
                    actionLink("Recordings", symbol: "waveform.path.ecg", identifier: "doctor.recordings") {
                        HistoryCalendarView(audience: .doctor)
                            .navigationTitle("Recordings")
                            .navigationBarTitleDisplayMode(.inline)
                    }
                    Divider().padding(.leading, 44)
                    actionLink("Diary", symbol: "heart.text.square", identifier: "doctor.diary") { DoctorDiaryView() }
                    Divider().padding(.leading, 44)
                    actionLink("Recording plan", symbol: "calendar.badge.clock", identifier: "doctor.schedule", detail: store.plan.summary) {
                        RecordingPlanEditView()
                    }
                    Divider().padding(.leading, 44)
                    actionLink(
                        "Baseline", symbol: "waveform.path.ecg.rectangle", identifier: "doctor.baseline",
                        detail: "\(store.baseline.heartRate) bpm, \(store.baseline.recordedAt.formatted(.dateTime.day().month().year()))"
                    ) { BaselineView() }
                    Divider().padding(.leading, 44)
                    HStack {
                        Label("Next visit", systemImage: "calendar")
                        Spacer()
                        Text(store.nextVisit, format: .dateTime.day().month().year())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                    Divider().padding(.leading, 44)
                    Button { confirmsNewVisit = true } label: {
                        HStack {
                            Label("Start a new visit", systemImage: "stethoscope")
                            Spacer()
                        }
                        .padding(.vertical, 10)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("doctor.newVisit")
                    Divider().padding(.leading, 44)
                    actionLink("Child's details", symbol: "person.text.rectangle", identifier: "doctor.details") { ChildDetailsEditView() }
                    Divider().padding(.leading, 44)
                    actionLink("Change clinic PIN", symbol: "key", identifier: "doctor.pin") { ChangePINView() }
                    Divider().padding(.leading, 44)
                    exportPDFRow
                    Divider().padding(.leading, 44)
                    exportAllRow
                }
                .card()
            }
            .padding()
        }
        .screenBackground()
        .exportPresentation(file: $sharedFile, failure: $exportFailure)
        .confirmationDialog("Start a new visit?", isPresented: $confirmsNewVisit, titleVisibility: .visible) {
            Button("Start a new visit") {
                store.startNewVisit()
                editsPlan = true
            }
        } message: {
            Text("Today becomes the last visit. Then set the next visit and check the recording plan.")
        }
        .navigationDestination(isPresented: $editsPlan) { RecordingPlanEditView(startsNewVisit: true) }
        .actionBar {
            Button(action: onExit) {
                Text("Exit doctor mode").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("doctor.exit")
        }
    }

    private var summaryCard: some View {
        let summary = VisitSummary.make(
            since: store.lastVisit, through: .now, plans: store.plans, reminderTimes: store.reminderTimes,
            recordings: store.recordings, diary: store.diary
        )
        return VStack(alignment: .leading, spacing: 14) {
            Text("Since last visit · \(store.lastVisit.formatted(.dateTime.day().month().year()))")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 8) {
                stat("\(summary.checksDone)/\(summary.checksExpected)", "checks")
                stat("\(summary.changes)", "changes")
                stat("\(summary.signs)", "signs")
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(summary.days.enumerated()), id: \.offset) { _, day in
                    let fraction = day.expected > 0 ? min(1, Double(day.done) / Double(day.expected)) : 0
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 3).fill(Color.secondary.opacity(0.15))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(day.hasSigns ? Color.orange : Color.accentColor)
                            .frame(height: max(day.done > 0 ? 3 : 0, 36 * fraction))
                    }
                    .frame(height: 36)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel(Text("\(day.day.formatted(.dateTime.day().month())), \(day.done) of \(day.expected) checks"))
                    .accessibilityValue(day.hasSigns ? Text("Signs noted") : Text(""))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityIdentifier("doctor.summary")
    }

    private func stat(_ value: String, _ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.bold().monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var exportAllRow: some View {
        Button(action: exportAll) {
            HStack {
                Label("Export all recordings", systemImage: "square.and.arrow.up")
                Spacer()
                if isPreparing { ProgressView() }
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isPreparing)
        .accessibilityIdentifier("doctor.exportAll")
    }

    private var exportPDFRow: some View {
        Button(action: exportPDF) {
            HStack {
                Label("Export PDF since last visit", systemImage: "doc.richtext")
                Spacer()
                if isPreparing { ProgressView() }
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isPreparing)
        .accessibilityIdentifier("doctor.exportPDF")
    }

    /// Drawn fresh on every tap. The signals are read and measured off the main actor.
    private func exportPDF() {
        isPreparing = true
        Task {
            do {
                let now = Date.now
                let data = await VisitReportPDF.render(store: store, since: store.lastVisit, now: now)
                let name = VisitReportPDF.fileName(childName: store.child.name, from: store.lastVisit, to: now)
                sharedFile = SharedFile(url: try await VisitReportPDF.write(data, named: name))
            } catch {
                exportFailure = error.localizedDescription
            }
            isPreparing = false
        }
    }

    /// Prepared fresh on every tap, so a stale zip is never shared.
    private func exportAll() {
        isPreparing = true
        Task {
            do {
                sharedFile = SharedFile(url: try await RecordingExporter.exportAll(store: store))
            } catch {
                exportFailure = error.localizedDescription
            }
            isPreparing = false
        }
    }

    private func actionLink<Destination: View>(
        _ title: LocalizedStringKey,
        symbol: String,
        identifier: String,
        detail: String? = nil,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                if let detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// "Please hand the phone to …" screens between the parent, doctor and nurse.
struct HandOverView: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let buttonTitle: LocalizedStringKey
    var buttonIdentifier = "handover.continue"
    let onContinue: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: symbol)
                    .font(.system(size: 72))
                    .foregroundStyle(.tint)
                    .padding(.top, 60)
                Text(title)
                    .font(.largeTitle.bold())
                Text(message)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .actionBar {
            Button(action: onContinue) {
                Text(buttonTitle).frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier(buttonIdentifier)
        }
    }
}

/// Pops the Home navigation stack back to Home.
struct ReturnHomeAction {
    private let action: () -> Void

    init(_ action: @escaping () -> Void) {
        self.action = action
    }

    func callAsFunction() {
        action()
    }
}

extension EnvironmentValues {
    @Entry var returnHome = ReturnHomeAction {}
}
