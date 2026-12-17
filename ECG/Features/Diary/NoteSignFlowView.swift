import SwiftUI

enum NoteEntryPoint: String, Identifiable {
    case symptoms, journal
    var id: Self { self }
}

/// Logs symptoms, their time and optional context. Save stores the entry first,
/// then `AfterSaveRoute` decides what follows: Emergency help, the offer to record now, or straight back.
struct NoteSignFlowView: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// The start the flow opened with, when it isn't now: for example midday on a past day.
    private let presetStart: Date?
    /// "Record now" after saving. The flow closes right after.
    private let onRecordNow: (DiaryEntry) -> Void

    private let recordingID: UUID?
    private let existingEntry: DiaryEntry?
    private let returnTitle: String
    private let onReturnToday: (() -> Void)?
    @State private var isSaving = false
    @State private var draft: NoteSignDraft
    @State private var showEmergency = false
    /// Set once the entry is saved.
    @State private var saved: Saved?
    @State private var closesAfterSaved = false

    private struct Saved: Equatable, Identifiable {
        var id: UUID { entry.id }
        var entry: DiaryEntry
        var route: AfterSaveRoute
    }

    /// `startedAt`: the start to keep when it isn't now, as on a past day. Today's entries start when saved.
    init(startedAt: Date? = nil, recording: RecordingEntry? = nil, linkedEntry: DiaryEntry? = nil, returnTitle: String = "Back to Today", onReturnToday: (() -> Void)? = nil, onRecordNow: @escaping (DiaryEntry) -> Void) {
        var initial = NoteSignDraft(now: linkedEntry?.startedAt ?? startedAt ?? .now)
        if recording != nil || linkedEntry != nil {
            initial.signs = linkedEntry?.signs ?? recording?.symptoms ?? []
            initial.text = linkedEntry?.text ?? recording?.notes ?? ""
            initial.isOngoing = linkedEntry?.wasOngoing ?? true
            initial.activity = linkedEntry?.activity
            initial.medicine = linkedEntry?.medicine ?? ""
            initial.isSpoken = linkedEntry?.isSpoken ?? false
            initial.highlights = linkedEntry?.highlights ?? []
        }
        _draft = State(initialValue: initial)
        recordingID = recording?.id
        existingEntry = linkedEntry
        self.returnTitle = returnTitle
        self.onReturnToday = onReturnToday
        presetStart = startedAt
        self.onRecordNow = onRecordNow
    }

    /// The preset start is on an earlier day than today.
    private var isPastDay: Bool {
        guard let presetStart else { return false }
        return !Calendar.current.isDateInToday(presetStart)
    }

    var body: some View {
        NavigationStack {
            NoteSignView(
                draft: $draft,
                medicineSuggestions: DiaryEntry.medicineSuggestions(from: store.diary),
                getsHelpNow: false,
                onEmergency: { showEmergency = true },
                isSaving: isSaving,
                onSave: save
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("noteSign.cancel")
                }
            }
        }
        .fullScreenCover(isPresented: $showEmergency) { EmergencyView() }
        .fullScreenCover(item: $saved, onDismiss: {
            if closesAfterSaved { dismiss() }
        }) { result in
            AfterSaveView(entry: result.entry, route: result.route, followsRecording: recordingID != nil, allowsLogAnother: existingEntry == nil && recordingID == nil, returnTitle: returnTitle,
                          onRecordNow: recordNow, onClose: closeSaved, onReturnToday: onReturnToday.map { action in
                { action(); closeSaved() }
            }) {
                draft = NoteSignDraft(now: presetStart ?? .now)
                closesAfterSaved = false
                saved = nil
            }.interactiveDismissDisabled()
        }
        .interactiveDismissDisabled(saved == nil && draft.canSave)
    }

    private func closeSaved() {
        closesAfterSaved = true
        saved = nil
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        let now = Date.now
        if isPastDay { draft.isOngoing = false }
        var entry = draft.entry(loggedAt: now)
        entry.entryKind = .symptom
        if let recordingID {
            guard let linked = store.saveSymptoms(draft, forRecording: recordingID, now: now) else { isSaving = false; return }
            entry = linked
        } else if let existingEntry {
            entry.id = existingEntry.id
            entry.loggedAt = existingEntry.loggedAt
            store.updateDiaryEntry(entry.id) { $0 = entry }
            guard store.storageProblem != .couldNotSave else { isSaving = false; return }
        } else {
            store.addDiaryEntry(entry)
            guard store.storageProblem != .couldNotSave else { isSaving = false; return }
        }
        Task {
            // The advice also reads the parent's note: a sign written but not ticked still counts.
            // The saved entry keeps only what the parent ticked.
            let written = await KeywordDiaryParser().parse(entry.text, now: now).signs
            var advised = entry
            advised.signs.formUnion(written)
            let route = AfterSaveRoute.route(for: advised)
            isSaving = false
            withAnimation(.smooth(duration: 0.3)) { saved = Saved(entry: entry, route: route) }
        }
    }

    private func recordNow(_ entry: DiaryEntry) {
        onRecordNow(entry)
        closeSaved()
    }
}

/// Symptom selection. Next asks when it started in a small sheet, then saves.
struct NoteSignView: View {
    @Binding var draft: NoteSignDraft
    /// Medicines noted before, most recent first. Kept for older entries; not asked any more.
    var medicineSuggestions: [String] = []
    /// Shows the red Get help now banner at the top.
    let getsHelpNow: Bool
    let onEmergency: () -> Void
    var isSaving = false
    let onSave: () -> Void

    @Environment(DemoStore.self) private var store
    @State private var showsNotes = false
    @State private var asksTime = false
    /// Save runs once the time sheet has closed, so the outcome never opens over it.
    @State private var savesAfterTime = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("How is \(store.child.firstName) feeling?")
                            .font(.title3.bold())
                        Text("Tap anything you noticed. It helps \(store.child.firstName)'s doctor.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image("MotherProfile").resizable().scaledToFit().frame(width: 60, height: 80).accessibilityHidden(true)
                }
                SpokenNoteHeader(isSpoken: draft.isSpoken, getsHelpNow: getsHelpNow, onEmergency: onEmergency)
                SymptomGrid(selection: $draft.signs)
                if showsNotes || !draft.text.isEmpty || draft.signs.contains(.worried) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("What else did you notice?").font(.caption).foregroundStyle(.secondary)
                        TextField("Write down any notes you want to log.", text: $draft.text, axis: .vertical)
                            .lineLimit(3...8).accessibilityIdentifier("noteSign.note")
                    }.padding(16).background(Color.baymoBackground, in: .rect(cornerRadius: 20))
                        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color(.separator).opacity(0.6), lineWidth: 0.5) }
                } else {
                    Button { withAnimation { showsNotes = true } } label: {
                        Label("Add Notes", systemImage: "plus.circle.fill").font(.subheadline)
                            .frame(maxWidth: .infinity).padding(.vertical, 4)
                    }.accessibilityIdentifier("noteSign.addNotes")
                }
            }.padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .loggingFooter {
            if !draft.canSave {
                Text("Pick at least one to continue.").font(.caption).foregroundStyle(.secondary)
            }
            Button { asksTime = true } label: { Text("Next").frame(maxWidth: .infinity) }
                .wideProminentButton().disabled(!draft.canSave || isSaving).accessibilityIdentifier("noteSign.save")
        }
        .sheet(isPresented: $asksTime, onDismiss: {
            guard savesAfterTime else { return }
            savesAfterTime = false
            onSave()
        }) {
            SymptomStartSheet(startedAt: $draft.startedAt) {
                savesAfterTime = true
                asksTime = false
            }
        }
        .tint(Color.accentColor)
        .navigationTitle("Log symptoms")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// When the symptoms started: one native date and time wheel, then Save.
struct SymptomStartSheet: View {
    @Binding var startedAt: Date
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                // Quick picks first, like a timer's presets; the wheel is for any other time.
                HStack(spacing: 8) {
                    ForEach(QuickStart.allCases) { pick in
                        let selected = abs(startedAt.timeIntervalSince(.now.addingTimeInterval(-pick.secondsAgo))) < 60
                        Button {
                            withAnimation(.snappy) { startedAt = .now.addingTimeInterval(-pick.secondsAgo) }
                        } label: {
                            Text(pick.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(selected ? Color.accentColor : .primary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(selected ? Color.baymoSurface : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 14)
                                        .strokeBorder(selected ? Color.accentColor : Color(.separator).opacity(0.6), lineWidth: selected ? 1.5 : 0.5)
                                }
                                .contentShape(.rect(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.selection, trigger: selected)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier(pick.identifier)
                    }
                }
                DatePicker("Started", selection: $startedAt, in: ...Date.now)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("noteSign.startedAt")
            }
            .padding(.top, 8)
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity, alignment: .top)
            .navigationTitle("When did it start?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // A sheet closes with an X, like every other sheet; a chevron means going back a screen.
                    Button("Cancel", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("noteSign.cancelTime")
                }
            }
            .actionBar {
                Button(action: onSave) { Text("Save").frame(maxWidth: .infinity) }
                    .wideProminentButton().accessibilityIdentifier("noteSign.confirmTime")
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(470), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private enum QuickStart: CaseIterable, Identifiable {
        case now, halfHour, hour
        var id: Self { self }
        var secondsAgo: TimeInterval {
            switch self { case .now: 0; case .halfHour: 30 * 60; case .hour: 60 * 60 }
        }
        var title: LocalizedStringKey {
            switch self { case .now: "Now"; case .halfHour: "30 min ago"; case .hour: "1 hour ago" }
        }
        var identifier: String {
            switch self { case .now: "noteSign.startedNow"; case .halfHour: "noteSign.started30"; case .hour: "noteSign.started60" }
        }
    }
}

/// The three Figma outcomes share a saved-entry summary. Clinical routing stays in AfterSaveRoute.
struct AfterSaveView: View {
    @Environment(DemoStore.self) private var store
    let entry: DiaryEntry
    let route: AfterSaveRoute
    var followsRecording = false
    var allowsLogAnother = true
    var returnTitle = "Back to Today"
    let onRecordNow: (DiaryEntry) -> Void
    let onClose: () -> Void
    var onReturnToday: (() -> Void)? = nil
    let onLogAnother: () -> Void

    private var emergency: Bool { route == .emergency }
    private var contactDoctor: Bool { route == .offerRecording(callTeam: true) }
    private var logged: Bool { !emergency && !contactDoctor }
    private var surface: Color { contactDoctor ? .baymoWarningSurface : .baymoSurface }
    private var title: String {
        contactDoctor ? String(localized: "Check with your doctor") : String(localized: "Symptoms logged")
    }

    /// The Figma wording: what was logged, then contact the doctor, then the hospital if the child seems unwell.
    /// "Within 24 hours" is the doctors' confirmed time frame (Figma says "today", decision #2).
    private var doctorMessage: String {
        let name = store.child.firstName
        let logged = entry.orderedSigns.filter { $0 != .worried }.map { $0.shortTitle.lowercased() }
        let intro = logged.isEmpty ? "" : String(localized: "You logged \(logged.formatted(.list(type: .and))). ")
        return intro + String(localized: "This may need a doctor, so please contact \(name)'s doctor within 24 hours. If \(name) seems unwell, go to the nearest hospital.")
    }

    var body: some View {
        if emergency {
            EmergencyView(symptoms: entry.orderedSigns, note: entry.text, isUrgent: true, closeTitle: followsRecording && onReturnToday == nil ? "Back to recording" : returnTitle,
                          closeIdentifier: "noteSign.notNow", onClose: onReturnToday ?? onClose)
        } else {
            outcome
        }
    }

    private var outcome: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 22) {
                    illustration
                    Text(title).font(.title.bold()).foregroundStyle(contactDoctor ? Color(light: 0x493513, dark: 0xFFE4A6) : .primary).multilineTextAlignment(.center)
                        .accessibilityIdentifier("symptoms.outcome.title")
                    if logged {
                        Text("You can see them any time in History.").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text(doctorMessage)
                            .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }
                    SavedSymptomsSummary(signs: entry.orderedSigns, note: entry.text)
                    if logged { NextCheckSummary() }
                }
                .padding(24)
                .frame(maxWidth: 560)
                .padding(.top, 60)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
            }
        }
        .background {
            LinearGradient(colors: [.baymoBackground, surface, surface], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                if contactDoctor && !followsRecording {
                    Button { onRecordNow(entry) } label: {
                        Text("Record a Check Now").foregroundStyle(.black).frame(maxWidth: .infinity)
                    }.wideProminentButton(tint: .baymoAttention).accessibilityIdentifier("noteSign.recordNow")
                } else {
                    Button(action: onClose) { Text("Done").frame(maxWidth: .infinity) }
                        .wideProminentButton().accessibilityIdentifier("symptoms.savedDone")
                }
                if !logged || allowsLogAnother {
                    Button(action: logged ? onLogAnother : (onReturnToday ?? onClose)) {
                        Text(logged ? "Log Another" : followsRecording && onReturnToday == nil ? "Back to recording" : returnTitle).frame(maxWidth: .infinity)
                    }.wideButton()
                        .accessibilityIdentifier(logged ? "symptoms.logAnother" : "noteSign.notNow")
                }
            }.padding(.horizontal, 24).padding(.vertical, 12)
        }
    }

    private var illustration: some View {
        Group {
            if contactDoctor {
                BaymoIllustration(name: "CareTeamIllustration", height: 206)
                    .offset(y: 40)
                    .background(surface)
                    .clipShape(.circle)
            } else {
                Image("SymptomsSaved").resizable().scaledToFit()
            }
        }.frame(width: 206, height: 206).accessibilityHidden(true)
    }


}

#Preview {
    NoteSignFlowView { _ in }
        .environment(DemoStore())
}
