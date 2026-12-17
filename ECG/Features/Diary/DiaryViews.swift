import SwiftUI

/// A sign the parent noted, read-only: the time and what the child was doing, the parent's words with each quote
/// highlighted, the sign and activity chips, and a link to the recording made during it. The doctor sees the same card.
struct DiaryEntryCard: View {
    @Environment(DemoStore.self) private var store
    let entry: DiaryEntry
    var audience: HistoryAudience = .parent
    /// Off inside a list section, which is already the card.
    var showsCard = true

    private var noteColor: Color { entry.signs.isEmpty ? .journalAccent : .symptomAccent }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: entry.orderedSigns.first?.symbol ?? "note.text")
                    .font(.subheadline.bold())
                    .foregroundStyle(noteColor)
                    .frame(width: 30, height: 30)
                    .background(noteColor.opacity(0.14), in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.kind == .activity ? "Activity" : entry.signs.isEmpty ? "Journal" : "Symptoms")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(entry.kind == .activity ? entry.activityTitle : headline)
                        .font(.headline)
                }
                Spacer(minLength: 0)
            }
            if !entry.text.isEmpty {
                Text(highlightedText)
                    .font(.body)
            }
            if entry.kind == .activity {
                HStack {
                    Text(entry.startedAt, format: .dateTime.hour().minute())
                    if let end = entry.endedAt {
                        Text("–")
                        Text(end, format: .dateTime.hour().minute())
                    }
                }.font(.subheadline).foregroundStyle(.secondary)
            }
            if !entry.medicine.isEmpty {
                Label("Medicine: \(entry.medicine)", systemImage: "pills.fill")
                    .font(.subheadline.weight(.medium))
            }
            if !entry.signs.isEmpty || entry.activity != nil {
                FlowLayout(spacing: 6) {
                    ForEach(entry.orderedSigns) { sign in
                        chip(sign.shortTitle, symbol: sign.symbol, tint: .symptomAccent)
                    }
                    if let activity = entry.activity {
                        chip(activity.title, symbol: activity.symbol, tint: .secondary)
                    }
                }
            }
            if let recording {
                NavigationLink {
                    switch audience {
                    case .parent: RecordingDetailView(entry: recording)
                    case .doctor: DoctorRecordingDetailView(entry: recording)
                    }
                } label: {
                    HStack {
                        Label("Recording made during this", systemImage: "waveform.path.ecg")
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .font(.subheadline.weight(.medium))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("diary.recordingLink")
            }
        }
        .modifier(OptionalCard(isOn: showsCard))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("diary.entryCard")
    }

    private var recording: RecordingEntry? {
        guard let id = entry.recordingID else { return nil }
        return store.recordings.first { $0.id == id }
    }

    /// "11:20 · at school", or only the time.
    private var headline: String {
        let time = entry.startedAt.formatted(.dateTime.hour().minute())
        return entry.activity.map { "\(time) · \($0.phrase)" } ?? time
    }

    /// The parent's words with a background on each quote that led to a sign.
    private var highlightedText: AttributedString {
        var text = AttributedString(entry.text)
        for (range, _) in entry.highlightRanges() {
            if let target = Range(range, in: text) {
                text[target].backgroundColor = Color.symptomAccent.opacity(0.28)
            }
        }
        return text
    }

    private func chip(_ title: String, symbol: String, tint: Color) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(tint == .secondary ? AnyShapeStyle(.secondary) : AnyShapeStyle(tint))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.12), in: .capsule)
    }
}

/// Changes to a noted sign: the signs, when it started, what the child was doing and the words. Parent only.
struct DiaryEntryEditor: View {
    @Environment(DemoStore.self) private var store
    let entryID: DiaryEntry.ID
    let onRecordNow: (DiaryEntry) -> Void

    var body: some View {
        if let entry = store.diary.first(where: { $0.id == entryID }) {
            let recording = entry.recordingID.flatMap { id in store.recordings.first { $0.id == id } }
            NoteSignFlowView(startedAt: entry.startedAt, recording: recording, linkedEntry: entry, returnTitle: "Back to symptoms", onRecordNow: onRecordNow)
        }
    }
}

/// "Medicine given": one optional line with the medicines noted before as chips.
struct MedicineField: View {
    @Binding var medicine: String
    let suggestions: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "pills.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Medicine given", text: $medicine)
                    .accessibilityIdentifier("noteSign.medicine")
            }
            .padding()
            .background(Color.baymoCard, in: .rect(cornerRadius: 16))
            if !suggestions.isEmpty {
                MedicineSuggestionChips(suggestions: suggestions, medicine: $medicine)
            }
        }
    }
}

/// Tapping a chip fills the medicine field.
struct MedicineSuggestionChips: View {
    let suggestions: [String]
    @Binding var medicine: String

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(suggestions, id: \.self) { suggestion in
                Button {
                    medicine = suggestion
                } label: {
                    Text(suggestion)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.12), in: .capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The standard card, or nothing when the view already sits in one.
private struct OptionalCard: ViewModifier {
    let isOn: Bool
    func body(content: Content) -> some View {
        if isOn { content.card() } else { content }
    }
}
