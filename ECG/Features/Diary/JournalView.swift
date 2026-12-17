import SwiftUI

struct JournalView: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let day: Date
    @State private var showVoice = false
    @State private var noteToEdit: DiaryEntry?
    @State private var selectedEntry: DiaryEntry?
    @State private var editing: DiaryEntry?
    @State private var pendingDeletion: SavedEntryDeletion?
    @State private var templateToConfirm: ActivityTemplate?
    @State private var showActivityChoices = false

    private var entries: [DiaryEntry] {
        store.diaryEntries(on: day).filter { $0.kind != .symptom }
    }

    private var pendingTemplates: [ActivityTemplate] {
        (store.preferences.activityTemplates ?? []).filter { $0.needsConfirmation(on: day, entries: store.diary) }
    }
    var body: some View {
        NavigationStack {
            List {
                // What happened today, in one place. The buttons at the bottom add to this list.
                Section {
                    if entries.isEmpty {
                        // An empty state, not a row: no white box, so it never looks like a field to type in.
                        VStack(spacing: 8) {
                            Image(systemName: "square.and.pencil")
                                .font(.system(size: 34)).foregroundStyle(.tint.opacity(0.7))
                                .padding(.bottom, 4)
                                .accessibilityHidden(true)
                            Text("Nothing logged yet").font(.headline).foregroundStyle(Color(.label))
                            Text("Add an activity, or say it and Baymo lists it for you.")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("journal.empty")
                    }
                    ForEach(entries) { entry in
                        journalRow(entry).listRowBackground(Self.rowBackground)
                    }
                } header: {
                    // The bar already names the journal and the day, so the list only labels its rows.
                    // No "Activities" label over an empty list: the empty state says it.
                    if !entries.isEmpty { Text("Activities") }
                }
                if !pendingTemplates.isEmpty {
                    Section {
                        ForEach(pendingTemplates) { template in
                            Button { templateToConfirm = template } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "repeat").foregroundStyle(.tint).frame(width: 24)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(template.title).foregroundStyle(.primary)
                                        Text("Review & log").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                }
                                // The whole row is tappable, not just its text.
                                .contentShape(.rect)
                            }.buttonStyle(.plain).accessibilityIdentifier("journal.template.\(template.title)")
                                .listRowBackground(Self.rowBackground)
                                .swipeActions {
                                    Button("Skip This Day") { skip(template) }.tint(.gray)
                                    Button("Stop Repeating", role: .destructive) {
                                        store.preferences.activityTemplates?.removeAll { $0.id == template.id }
                                    }
                                }
                        }
                    } header: {
                        Text("To review")
                    } footer: {
                        Text("These are planned activities, not logged entries.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            // The same white page and wave as Log symptoms.
            .screenBackground()
            // One title, in the bar: whose journal, and which day underneath.
            .navigationTitle("\(store.child.firstName)'s Activity Journal")
            .navigationSubtitle(dayTitle(for: day))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Done, not an X: every entry is already saved, and Done says so. As in Apple Health's logging
                // sheets, the add actions own the bottom and closing sits at the top; the grabber also closes it.
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("journal.close")
                }
            }
            // The two ways to add an activity sit together, at the bottom where a thumb reaches.
            // On the glass bar, not a white panel, so the page's wave shows behind them.
            .actionBar {
                Button { showActivityChoices = true } label: {
                    Label("Add Activity", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .wideProminentButton().accessibilityIdentifier("journal.addActivity")
                Button { showVoice = true } label: {
                    Label("Say It Instead", systemImage: "mic.fill").frame(maxWidth: .infinity)
                }
                .wideButton().accessibilityIdentifier("journal.speak")
            }
            .presentationDragIndicator(.visible)
            .confirmDeletion($pendingDeletion, in: store)
            .sheet(isPresented: $showActivityChoices) { DailyActivityPicker(day: day) }
            .sheet(item: $selectedEntry) { SavedDiaryEntrySheet(entry: $0) }
            .sheet(item: $editing) { entry in ActivityEditor(entry: entry, title: entry.activityTitle, day: day) }
            .sheet(item: $templateToConfirm) { template in
                ActivityEditor(title: template.title, day: day, template: template)
            }
            .sheet(isPresented: $showVoice) { JournalVoiceView(day: day) }
            .sheet(item: $noteToEdit) { entry in
                JournalNoteEditor(day: entry.startedAt, entry: entry)
            }
        }
    }

    /// A soft tint so the list reads as a card on the white page, as the Home tiles do.
    private static let rowBackground = Color.baymoCard

    private func skip(_ template: ActivityTemplate) {
        guard let index = store.preferences.activityTemplates?.firstIndex(where: { $0.id == template.id }) else { return }
        store.preferences.activityTemplates?[index].skippedDays.append(Calendar.current.startOfDay(for: day))
    }

    private func journalRow(_ entry: DiaryEntry) -> some View {
        Button {
            selectedEntry = entry
        } label: {
            JournalEntryRow(title: entry.title, symbol: entry.kind == .activity ? activitySymbol(entry.activityTitle) : "note.text",
                            start: entry.startedAt, end: entry.endedAt, inset: false, showsBackground: false)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("journal.activity.\(entry.activityTitle)")
        .contextMenu {
            Button("Edit", systemImage: "pencil") { edit(entry) }
            Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = .diary(entry) }
        }
        .accessibilityAction(named: "Edit") { edit(entry) }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = .diary(entry) }
            Button("Edit", systemImage: "pencil") { edit(entry) }.tint(.accentColor)
        }
    }

    /// Swipe and long-press Edit go straight to the editor; a tap opens the entry first, as in History.
    private func edit(_ entry: DiaryEntry) {
        if entry.kind == .activity { editing = entry }
        else { noteToEdit = entry }
    }
}

/// The time and note editor for both new and previously logged activities.
struct ActivityEditor: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: DiaryEntry?
    private let template: ActivityTemplate?
    private let title: String
    @State private var start: Date
    @State private var note: String
    @State private var pendingDeletion: SavedEntryDeletion?

    init(entry: DiaryEntry? = nil, title: String, day: Date, template: ActivityTemplate? = nil, quickEntry: Bool = false) {
        self.entry = entry
        self.template = template
        self.title = entry?.activityTitle ?? title
        _start = State(initialValue: entry?.startedAt ?? template?.occurrence(on: day) ?? entryDate(on: day))
        _note = State(initialValue: entry?.text ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                // Like Clock's alarm editor: the name in the bar, the wheel straight under it, nothing extra.
                VStack(spacing: 16) {
                    DatePicker("Time", selection: $start, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("activity.time")
                    // Optional, and always there: no extra button to open it.
                    TextField("What did you notice? (Optional)", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(.horizontal, 16).padding(.vertical, 14)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
                        .accessibilityIdentifier("activity.note")
                    if let entry {
                        if let end = entry.endedAt {
                            LabeledContent("End time", value: start.addingTimeInterval(end.timeIntervalSince(entry.startedAt)), format: .dateTime.hour().minute())
                        }
                        ForEach(entry.orderedSigns) { sign in
                            Label(sign.title, systemImage: sign.symbol)
                        }
                        if let activity = entry.activity {
                            Label(activity.title, systemImage: activity.symbol)
                        }
                        if !entry.medicine.isEmpty { Label(entry.medicine, systemImage: "pills") }
                        if let id = entry.recordingID, let recording = store.recordings.first(where: { $0.id == id }) {
                            NavigationLink { RecordingDetailView(entry: recording) } label: {
                                DetailRow(title: "Recording Made During This", subtitle: formattedDuration(recording.duration),
                                          symbol: "waveform.path.ecg.rectangle")
                            }.buttonStyle(.plain).accessibilityIdentifier("diary.recordingLink")
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationSubtitle(dayTitle(for: start))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("activity.cancel")
                }
                if entry != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", systemImage: "checkmark", action: save)
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("activity.save")
                    }
                }
            }
            .actionBar {
                if let entry {
                    Button("Delete Activity", systemImage: "trash", role: .destructive) {
                        pendingDeletion = .diary(entry)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("activity.delete")
                } else {
                    Button(action: save) { Text("Log").frame(maxWidth: .infinity) }
                        .wideProminentButton().accessibilityIdentifier("activity.save")
                }
            }
            .confirmDeletion($pendingDeletion, in: store) { dismiss() }
            .background(Color(.systemGroupedBackground))
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(440), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private func save() {
        // One of each activity a day: logging one that's already there updates it instead of adding another.
        let existing = entry ?? store.sameDayActivity(title, on: start)
        var saved = existing ?? DiaryEntry(startedAt: start, wasOngoing: false, loggedAt: .now, signs: [], text: "", isSpoken: false, highlights: [])
        saved.entryKind = .activity
        let enteredTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.activityTitle = enteredTitle.isEmpty ? String(localized: "Activity") : enteredTitle
        if !enteredTitle.isEmpty {
            store.preferences.hiddenActivities?.removeAll {
                $0.localizedCaseInsensitiveCompare(saved.activityTitle) == .orderedSame
            }
        }
        if !enteredTitle.isEmpty, !DailyActivityPicker.titles.contains(saved.activityTitle),
           !store.preferences.savedCustomActivities.contains(where: { $0.localizedCaseInsensitiveCompare(saved.activityTitle) == .orderedSame }) {
            store.preferences.customActivities = store.preferences.savedCustomActivities + [saved.activityTitle]
        }
        // Keep an existing end time the same length after moving the start.
        if let existing, let end = existing.endedAt { saved.endedAt = start.addingTimeInterval(end.timeIntervalSince(existing.startedAt)) }
        saved.startedAt = start
        saved.text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // Confirming a planned activity records this occurrence; the plan itself is unchanged.
        if let template, var templates = store.preferences.activityTemplates,
           let index = templates.firstIndex(where: { $0.id == template.id }) {
            templates[index].confirmedOccurrences[saved.id] = start
            store.preferences.activityTemplates = templates
        }
        if existing == nil { store.addDiaryEntry(saved) }
        else { store.updateDiaryEntry(saved.id) { $0 = saved } }
        dismiss()
    }
}

/// The same date/time controls for a saved activity and a voice suggestion.
struct ActivityTimeFields: View {
    @Binding var start: Date?
    @Binding var end: Date?
    let day: Date
    @State private var choosingStart = false
    @State private var proposedStart = Date.now

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("When").font(.subheadline.weight(.semibold))
            BaymoFormCard {
                if let start {
                    DatePicker("Date", selection: Binding(get: { start }, set: { self.start = $0 }), displayedComponents: .date)
                    Divider()
                    DatePicker("Start time", selection: Binding(get: { start }, set: { self.start = $0 }), displayedComponents: .hourAndMinute)
                } else {
                    Button {
                        proposedStart = min(entryDate(on: day), .now)
                        choosingStart = true
                    } label: {
                        Label("Choose start time", systemImage: "clock").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }.accessibilityIdentifier("activity.chooseStart")
                    Text("Time is optional. Without it, we use the time you save this entry.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let end {
                    Divider()
                    DatePicker("End date", selection: Binding(get: { end }, set: { self.end = $0 }), displayedComponents: .date)
                    Divider()
                    DatePicker("End time", selection: Binding(get: { end }, set: { self.end = $0 }), displayedComponents: .hourAndMinute)
                    Button("Remove End Time", systemImage: "minus.circle") { self.end = nil }
                        .font(.subheadline).accessibilityIdentifier("activity.removeEnd")
                } else if let start {
                    Divider()
                    Button("Add End Time (Optional)", systemImage: "plus.circle") { end = start }
                        .font(.subheadline).accessibilityIdentifier("activity.addEnd")
                }
            }
            if let start, let end, end < start {
                Text("The end is earlier than the start. You can adjust it, or save the times as entered.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $choosingStart) {
            NavigationStack {
                Form {
                    DatePicker("Date", selection: $proposedStart, displayedComponents: .date)
                    DatePicker("Start time", selection: $proposedStart, displayedComponents: .hourAndMinute)
                }
                .navigationTitle("Start time").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosingStart = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { start = proposedStart; choosingStart = false }.accessibilityIdentifier("activity.setStart")
                    }
                }
            }.presentationDetents([.medium])
        }
    }
}

private func entryDate(on day: Date) -> Date {
    JournalActivityDraft.defaultStart(on: day)
}

func activitySymbol(_ title: String) -> String {
    switch title.lowercased() {
    case "wake up": "sunrise.fill"
    case "breakfast": "cup.and.saucer.fill"
    case "meal", "lunch", "dinner": "fork.knife"
    case "snack": "carrot.fill"
    case "school": "backpack.fill"
    case "homework": "pencil.and.ruler.fill"
    case "music lesson": "music.note"
    case "morning sunlight": "sun.max.fill"
    case "play outside", "play": "figure.play"
    case "sport", "football": "figure.soccer"
    case "run": "figure.run"
    case "swim", "swimming": "figure.pool.swim"
    case "bike ride": "bicycle"
    case "walk": "figure.walk"
    case "nap", "rest": "moon.zzz.fill"
    case "bath": "bathtub.fill"
    case "reading": "book.fill"
    case "screen time": "tv.fill"
    case "medicine": "pills.fill"
    case "sleep": "bed.double.fill"
    default: "sparkles"
    }
}
