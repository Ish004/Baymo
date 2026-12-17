import SwiftUI

/// The parent's diary since the last visit, for the doctor: a count per sign, then the entries
/// newest first by day. Read-only. A recording with ticked signs and no diary entry shows as its own "Signs on" card,
/// so each episode is listed once.
struct DoctorDiaryView: View {
    @Environment(DemoStore.self) private var store
    @State private var filter: Symptom?

    private let calendar = Calendar.current

    var body: some View {
        let counts = VisitSummary.signCounts(since: store.lastVisit, recordings: store.recordings, diary: store.diary)
        let groups = dayGroups
        let medicineTimes = VisitSummary.medicineCount(since: store.lastVisit, diary: store.diary)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if counts.isEmpty {
                    Text("No signs noted since the last visit.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(counts, id: \.sign) { count in
                            Text(line(for: count))
                                .font(.subheadline)
                                .accessibilityIdentifier("doctor.diary.count")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
                if medicineTimes > 0 {
                    Label(String(AttributedString(localized: "Medicine noted · ^[\(medicineTimes) time](inflect: true) since last visit").characters), systemImage: "pills.fill")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                        .accessibilityIdentifier("doctor.diary.medicine")
                }
                ForEach(groups, id: \.day) { group in
                    Text(group.day, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.headline)
                        .padding(.top, 6)
                    ForEach(group.items) { item in
                        switch item {
                        case .entry(let entry):
                            DiaryEntryCard(entry: entry, audience: .doctor)
                        case .recording(let recording):
                            signsCard(recording)
                        }
                    }
                }
                if groups.isEmpty && filter != nil {
                    Text("Nothing with this sign.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .screenBackground()
        .navigationTitle("Diary")
        .navigationSubtitle("Since \(store.lastVisit.formatted(.dateTime.day().month()))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Sign", selection: $filter) {
                        Text("All signs").tag(Symptom?.none)
                        ForEach(Symptom.allCases) { sign in
                            Text(sign.shortTitle).tag(Symptom?.some(sign))
                        }
                    }
                } label: {
                    Label("Filter", systemImage: filter == nil
                        ? "line.3.horizontal.decrease.circle"
                        : "line.3.horizontal.decrease.circle.fill")
                }
                .accessibilityIdentifier("doctor.diary.filter")
            }
        }
    }

    // MARK: - Rows

    /// "Racing heart · 4 times · 3 after sport · mostly 10:00–12:00"
    private func line(for count: SignCount) -> String {
        var parts = [count.sign.shortTitle, String(AttributedString(localized: "^[\(count.times) time](inflect: true)").characters)]
        if let activity = count.topActivity {
            parts.append("\(count.topActivityCount) \(activity.phrase)")
        }
        if let hour = count.topBlockStartHour {
            parts.append(String(localized: "mostly \(String(format: "%02d:00", hour))–\(String(format: "%02d:00", hour + 2))"))
        }
        return parts.joined(separator: " · ")
    }

    private func signsCard(_ recording: RecordingEntry) -> some View {
        NavigationLink {
            DoctorRecordingDetailView(entry: recording)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Signs on \(recording.date.formatted(.dateTime.day().month()))")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                FlowLayout(spacing: 6) {
                    ForEach(recording.notedSymptoms) { sign in
                        Label(sign.shortTitle, systemImage: sign.symbol)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.orange.opacity(0.12), in: .capsule)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .card()
        .accessibilityIdentifier("doctor.diary.signsCard")
    }

    // MARK: - Data

    private enum Item: Identifiable {
        case entry(DiaryEntry)
        case recording(RecordingEntry)

        var id: UUID {
            switch self {
            case .entry(let entry): entry.id
            case .recording(let recording): recording.id
            }
        }

        var date: Date {
            switch self {
            case .entry(let entry): entry.startedAt
            case .recording(let recording): recording.date
            }
        }
    }

    /// Entries and unlinked sign recordings since the last visit that match the filter, grouped by day, newest first.
    private var dayGroups: [(day: Date, items: [Item])] {
        let start = calendar.startOfDay(for: store.lastVisit)
        var items: [Item] = store.diary
            .filter { $0.startedAt >= start && (filter.map($0.signs.contains) ?? true) }
            .map(Item.entry)
        items += store.recordings
            .filter { $0.date >= start && $0.diaryEntryID == nil && !$0.symptoms.isEmpty && (filter.map($0.symptoms.contains) ?? true) }
            .map(Item.recording)
        let byDay = Dictionary(grouping: items) { calendar.startOfDay(for: $0.date) }
        return byDay.keys.sorted(by: >).map { day in
            (day, byDay[day, default: []].sorted { $0.date > $1.date })
        }
    }
}
