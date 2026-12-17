import SwiftUI
import UIKit

/// Journal voice notes own their capture, review and save flow. Symptoms are logged separately.
struct JournalVoiceView: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let day: Date
    @State private var speech = SpeechCapture()
    @State private var phase = Phase.preparing
    @State private var transcript = ""
    @State private var activities: [JournalActivityDraft] = []
    @State private var startedListening = Date.now
    @State private var editingID: UUID?
    @State private var addingActivity = false
    @State private var work: Task<Void, Never>?
    @State private var showDiscard = false
    @State private var showTranscript = false
    @State private var spoken = false

    private enum Phase { case preparing, listening, finishing, review, typing, unavailable, microphoneOff }
    private var cleanText: String { transcript.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(phase == .review ? "Here's what Baymo heard" : "What did \(store.child.firstName) do today?")
                            .font(.title3.bold())
                        Text(phase == .review
                             ? "Review the activities. Times and notes are optional. Tap to edit or swipe to remove."
                             : "Tell us about meals, medicine, play and sleep. Include times when you can. Log symptoms separately in Symptoms.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }.listRowBackground(Color.clear).listRowInsets(.init(top: 12, leading: 0, bottom: 12, trailing: 0))

                if phase == .review {
                    ForEach(activities) { activity in
                        Section {
                        Button { editingID = activity.id } label: {
                            JournalEntryRow(title: activity.title, symbol: activitySymbol(activity.title), start: activity.startedAt, end: activity.endedAt, inset: false)
                        }.buttonStyle(.plain)
                            .accessibilityIdentifier("journal.voice.activity.\(activity.title)")
                            .swipeActions {
                                Button("Delete", role: .destructive) { activities.removeAll { $0.id == activity.id } }
                                Button("Edit") { editingID = activity.id }.tint(.accentColor)
                            }
                        }.listRowBackground(Color.baymoBackground).listRowSeparator(.hidden)
                    }
                    Section {
                        Button("Add Activity", systemImage: "plus.circle") { addingActivity = true }
                            .accessibilityIdentifier("journal.voice.addActivity")
                    }.listRowBackground(Color.baymoBackground)
                    Section {
                        DisclosureGroup("What you said", isExpanded: $showTranscript) {
                            Text(transcript).textSelection(.enabled)
                                .accessibilityIdentifier("journal.voice.reviewTranscript")
                        }
                        Text("The full transcript will also be saved as a journal note.").font(.caption).foregroundStyle(.secondary)
                    }.listRowBackground(Color.baymoBackground)
                } else if phase == .typing {
                    Section("Your day") {
                        TextField("Write about the day", text: $transcript, axis: .vertical)
                            .lineLimit(8...14).accessibilityIdentifier("journal.voice.text")
                    }.listRowBackground(Color.baymoBackground)
                } else if phase == .listening || phase == .finishing {
                    Section {
                        Text(speech.liveText.isEmpty ? "Listening…" : speech.liveText)
                            .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
                            .accessibilityIdentifier("journal.voice.transcript")
                    }.listRowBackground(Color.baymoBackground)
                    Section {
                        VStack(spacing: 16) {
                            Image(systemName: "waveform").font(.system(size: 44)).foregroundStyle(.tint)
                                .accessibilityHidden(true)
                            TimelineView(.periodic(from: startedListening, by: 1)) { context in
                                let elapsed = max(0, Int(context.date.timeIntervalSince(startedListening)))
                                Text(String(format: "%d:%02d", elapsed / 60, elapsed % 60)).monospacedDigit().foregroundStyle(.secondary)
                            }
                            if phase == .finishing { ProgressView("Finishing transcript…") }
                        }.frame(maxWidth: .infinity)
                    }.listRowBackground(Color.clear)
                } else if phase == .preparing {
                    Section {
                        if let progress = speech.downloadProgress {
                            ProgressView("Getting speech ready…", value: progress)
                        } else { ProgressView("Getting microphone ready…") }
                    }.listRowBackground(Color.clear)
                } else {
                    Section {
                        Label(phase == .microphoneOff ? "Microphone access is off" : "Voice recording isn't available right now", systemImage: "mic.slash")
                            .font(.headline)
                        Text("You can still write about the day and review activities before saving.").foregroundStyle(.secondary)
                    }.listRowBackground(Color.baymoBackground)
                }
            }
            .listStyle(.insetGrouped).listSectionSpacing(12).scrollContentBackground(.hidden)
            .background { BaymoJournalBackground() }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Say It Instead")
            .navigationSubtitle(day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        if !cleanText.isEmpty || !speech.liveText.isEmpty { showDiscard = true } else { dismiss() }
                    }.accessibilityIdentifier("journal.voice.cancel")
                        .confirmationDialog("Discard this voice note?", isPresented: $showDiscard, titleVisibility: .visible) {
                            Button("Discard", role: .destructive) { dismiss() }
                            Button("Keep Editing", role: .cancel) { }
                        }
                }
            }
            .actionBar { actions }
            .sheet(isPresented: Binding(get: { editingID != nil }, set: { if !$0 { editingID = nil } })) {
                if let index = activities.firstIndex(where: { $0.id == editingID }) {
                    JournalDraftEditor(draft: activities[index], day: day) { updated in
                        if let index = activities.firstIndex(where: { $0.id == updated.id }) { activities[index] = updated }
                        editingID = nil
                    }
                }
            }
            .sheet(isPresented: $addingActivity) {
                JournalDraftEditor(draft: JournalActivityDraft(title: "", startedAt: nil, endedAt: nil, note: ""), day: day, isNew: true) { activity in
                    activities.append(activity)
                    addingActivity = false
                }
            }
        }
        .presentationDetents([.large]).presentationDragIndicator(.visible)
        .interactiveDismissDisabled(phase == .listening || !cleanText.isEmpty)
        .task { await start() }
        .onDisappear { work?.cancel(); speech.cancel() }
    }

    @ViewBuilder private var actions: some View {
        switch phase {
        case .listening:
            Button { work = Task { await stop() } } label: {
                Image(systemName: "stop.fill").font(.title2).frame(width: 60, height: 60)
            }.buttonStyle(.glassProminent).tint(.baymoButton).buttonBorderShape(.circle)
                .accessibilityLabel("Stop recording").accessibilityIdentifier("journal.voice.stop")
                .frame(maxWidth: .infinity)
            Text("Tap when you're done").font(.caption).foregroundStyle(.secondary)
        case .review:
            Button("Record Again") { work = Task { await start() } }.frame(maxWidth: .infinity, minHeight: 44)
            Button(action: save) {
                Text(activities.isEmpty ? "Save journal note" : "Add \(activities.count) activities")
                    .frame(maxWidth: .infinity)
            }.wideProminentButton().accessibilityIdentifier("journal.voice.save")
        case .typing:
            Button { review(transcript) } label: { Text("Review").frame(maxWidth: .infinity) }
                .wideProminentButton().accessibilityIdentifier("journal.voice.review")
        case .unavailable, .microphoneOff:
            if phase == .microphoneOff {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }.frame(maxWidth: .infinity, minHeight: 44)
            } else {
                Button("Try Again") { work = Task { await start() } }.frame(maxWidth: .infinity, minHeight: 44)
            }
            Button { spoken = false; phase = .typing } label: { Text("Write Instead").frame(maxWidth: .infinity) }
                .wideProminentButton().accessibilityIdentifier("journal.voice.type")
        case .preparing, .finishing: EmptyView()
        }
    }

    private func start() async {
        phase = .preparing
        speech.sampleMode = store.usesSampleVoiceNote
        speech.sampleText = JournalVoiceDraft.sample
        await speech.checkAvailability()
        guard !Task.isCancelled else { return }
        guard speech.availability != .unavailable else { phase = .unavailable; return }
        do {
            try await speech.start()
            guard !Task.isCancelled else { speech.cancel(); return }
            startedListening = .now
            phase = .listening
        } catch SpeechCapture.Failure.microphoneOff { phase = .microphoneOff }
        catch { phase = .unavailable }
    }

    private func stop() async {
        guard phase == .listening else { return }
        phase = .finishing
        let text = await speech.stop()
        guard !Task.isCancelled else { return }
        spoken = true
        review(text)
    }

    private func review(_ text: String) {
        transcript = text.trimmingCharacters(in: .whitespacesAndNewlines)
        activities = JournalVoiceDraft.activities(in: transcript, on: day)
        showTranscript = true
        phase = .review
    }

    private func save() {
        let now = Date.now
        for activity in activities {
            if var entry = activity.entry(loggedAt: now, on: day) { entry.isSpoken = spoken; store.addDiaryEntry(entry) }
        }
        var note = DiaryEntry(startedAt: min(day, now), wasOngoing: false, loggedAt: now, signs: [], text: cleanText, isSpoken: spoken, highlights: [])
        note.entryKind = .journal
        store.addDiaryEntry(note)
        dismiss()
    }
}

private struct JournalDraftEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: JournalActivityDraft
    let day: Date
    var isNew = false
    let onSave: (JournalActivityDraft) -> Void
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Activity").font(.subheadline.weight(.semibold))
                        TextField("Activity Name", text: $draft.title).padding(18)
                            .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                            .accessibilityIdentifier("journal.draft.title")
                    }
                    ActivityTimeFields(start: $draft.startedAt, end: $draft.endedAt, day: day)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notes (optional)").font(.subheadline.weight(.semibold))
                        TextField("Add a note about this activity", text: $draft.note, axis: .vertical)
                            .lineLimit(3...8).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                    }
                }.padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { BaymoJournalBackground() }
            .navigationTitle(isNew ? "Add activity" : "Edit activity").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .actionBar {
                Button { onSave(draft); dismiss() } label: { Text(isNew ? "Add activity" : "Save changes").frame(maxWidth: .infinity) }
                    .wideProminentButton()
                    .accessibilityIdentifier("journal.draft.save")
            }
        }
    }
}

struct JournalEntryRow: View {
    let title: String
    let symbol: String
    let start: Date?
    var end: Date?
    var inset = true
    var showsBackground = true
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.body).foregroundStyle(.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                if let start {
                    HStack(spacing: 3) {
                        Text(start, format: .dateTime.hour().minute())
                        if let end {
                            Text("–")
                            Text(end, format: .dateTime.hour().minute())
                            if !Calendar.current.isDate(start, inSameDayAs: end) { Text(end, format: .dateTime.day().month(.abbreviated)) }
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                } else { Text("Time optional").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 4)
            // A chevron alone says "opens", as in Settings and Health; a "Detail" word beside it only repeats it.
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(inset ? 14 : 0).frame(minHeight: 44)
        .background(showsBackground ? Color.baymoBackground : .clear, in: .rect(cornerRadius: 22))
        .contentShape(.rect)
    }
}

struct JournalNoteEditor: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let day: Date
    var entry: DiaryEntry?
    @State private var text = ""
    @State private var date = Date.now
    @State private var loaded = false
    private var hasChanges: Bool { text != (entry?.text ?? "") || date != (entry?.startedAt ?? day) }
    var body: some View {
        NavigationStack {
            Form {
                Section("Journal note") {
                    TextField("Write about the day", text: $text, axis: .vertical).lineLimit(5...12).accessibilityIdentifier("journal.note.text")
                }
                Section { DatePicker("When", selection: $date) }
            }
            .scrollContentBackground(.hidden).background { BaymoJournalBackground() }
            .navigationTitle(entry == nil ? "Add to journal" : "Edit journal note").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } } }
            .actionBar {
                Button {
                    var saved = entry ?? DiaryEntry(startedAt: date, wasOngoing: false, loggedAt: .now, signs: [], text: "", isSpoken: false, highlights: [])
                    saved.startedAt = date
                    saved.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    saved.entryKind = .journal
                    if entry == nil { store.addDiaryEntry(saved) } else { store.updateDiaryEntry(saved.id) { $0 = saved } }
                    dismiss()
                } label: { Text("Save").frame(maxWidth: .infinity) }
                    .wideProminentButton().accessibilityIdentifier("journal.note.save")
            }
            .onAppear {
                guard !loaded else { return }; loaded = true
                text = entry?.text ?? ""
                date = entry?.startedAt ?? min(day, .now)
            }
        }.interactiveDismissDisabled(hasChanges)
    }
}
