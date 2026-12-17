import SwiftUI

/// A saved row has one destination throughout the caregiver app: the same detail sheet for symptoms,
/// activities and notes, with Edit leading to the editor. An activity no longer opens straight into its time editor.
struct SavedDiaryEntrySheet: View {
    let entry: DiaryEntry

    var body: some View {
        DiaryDetailView(entryID: entry.id)
    }
}

private struct DiaryDetailView: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let entryID: UUID
    @State private var editing = false
    @State private var pendingDeletion: SavedEntryDeletion?
    @State private var pendingRecording: DiaryEntry?
    @State private var showsRecording = false

    private var entry: DiaryEntry? { store.diary.first { $0.id == entryID } }
    private var title: String {
        guard let entry else { return "" }
        switch entry.kind {
        case .symptom: return String(localized: "Logged symptoms")
        case .activity: return entry.activityTitle
        case .journal: return String(localized: "Journal note")
        }
    }

    /// "22 Nov at 7.30 PM", and when it ended if it has an end.
    private var subtitle: String {
        guard let entry else { return "" }
        let start = entry.startedAt.formatted(.dateTime.day().month().hour().minute())
        guard let end = entry.endedAt else { return start }
        return String(localized: "\(start) until \(end.formatted(.dateTime.hour().minute()))")
    }

    private func sectionTitle(for entry: DiaryEntry) -> LocalizedStringKey {
        switch entry.kind {
        case .symptom: "Symptoms & Notes"
        case .activity: "Time & Notes"
        case .journal: "Notes"
        }
    }

    private func editLabel(for entry: DiaryEntry) -> LocalizedStringKey {
        switch entry.kind {
        case .symptom: "Edit symptoms and notes"
        case .activity: "Edit time and notes"
        case .journal: "Edit"
        }
    }

    /// "7.30 AM", or "7.30 AM – 8.15 AM" when the activity has an end.
    private func timeText(for entry: DiaryEntry) -> String {
        let start = entry.startedAt.formatted(date: .omitted, time: .shortened)
        guard let end = entry.endedAt else { return start }
        return "\(start) – \(end.formatted(date: .omitted, time: .shortened))"
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                if let entry {
                    VStack(alignment: .leading, spacing: 24) {
                        // As on a check's detail: the section named in its header, Edit at the header's trailing edge,
                        // and one white card with each symptom and its icon, then the notes.
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(sectionTitle(for: entry)).font(.headline)
                                    .accessibilityAddTraits(.isHeader)
                                Spacer()
                                Button("Edit") { editing = true }
                                    .accessibilityLabel(editLabel(for: entry))
                                    .accessibilityIdentifier("diary.detail.edit")
                            }
                            .padding(.horizontal, 4)
                            VStack(alignment: .leading, spacing: 10) {
                                if entry.kind == .activity {
                                    // When it happened, with the activity's icon, where symptoms list each symptom.
                                    Label {
                                        Text(timeText(for: entry))
                                    } icon: {
                                        Image(systemName: activitySymbol(entry.activityTitle)).foregroundStyle(.tint).frame(width: 28)
                                    }
                                    .padding(.vertical, 2)
                                    Divider().padding(.vertical, 4)
                                }
                                if !entry.signs.isEmpty {
                                    ForEach(entry.orderedSigns) { sign in
                                        Label {
                                            Text(sign.title)
                                        } icon: {
                                            Image(systemName: sign.symbol).foregroundStyle(.tint).frame(width: 28)
                                        }
                                        .padding(.vertical, 2)
                                    }
                                    // What the child was doing, with the symptoms it belongs to.
                                    if let activity = entry.activity {
                                        Label(activity.title, systemImage: activity.symbol).foregroundStyle(.secondary)
                                    }
                                    Divider().padding(.vertical, 4)
                                }
                                Text(entry.text.isEmpty ? "No notes added" : entry.text)
                                    .foregroundStyle(entry.text.isEmpty ? .secondary : .primary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                            .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("diary.detail.summary")
                        }
                        if !entry.medicine.isEmpty { BaymoFormCard { Label(entry.medicine, systemImage: "pills") } }
                        if let id = entry.recordingID, let recording = store.recordings.first(where: { $0.id == id }) {
                            // The same row as "See Full Recording" on a check's detail.
                            NavigationLink { RecordingDetailView(entry: recording) } label: {
                                DetailRow(title: "Recording Made During This",
                                          subtitle: "\(recording.status.parentShortTitle) · \(formattedDuration(recording.duration))",
                                          symbol: "waveform.path.ecg.rectangle")
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("diary.recordingLink")
                        }
                        // "Delete Activity" for an activity, "Delete Entry" otherwise, matching the question that follows.
                        Button(SavedEntryDeletion.diary(entry).actionTitle, systemImage: "trash", role: .destructive) {
                            pendingDeletion = .diary(entry)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("diary.detail.delete")
                    }.padding(24)
                }
            }
            .background { BaymoJournalBackground() }
            // One title, in the bar, with when it happened underneath: nothing repeated in the content.
            .navigationTitle(title)
            .navigationSubtitle(subtitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("diary.detail.close") }
            }
            .sheet(isPresented: $editing, onDismiss: {
                if pendingRecording != nil { showsRecording = true }
            }) {
                if let entry {
                    switch entry.kind {
                    case .activity: ActivityEditor(entry: entry, title: entry.activityTitle, day: entry.startedAt)
                    case .journal: JournalNoteEditor(day: entry.startedAt, entry: entry)
                    case .symptom: DiaryEntryEditor(entryID: entryID, onRecordNow: { pendingRecording = $0 })
                    }
                }
            }
            .fullScreenCover(isPresented: $showsRecording, onDismiss: { pendingRecording = nil }) {
                if let pendingRecording { RecordingFlowView(diaryEntryID: pendingRecording.id) }
            }
            .confirmDeletion($pendingDeletion, in: store)
            .onChange(of: store.diary.count) { if entry == nil { dismiss() } }
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}
