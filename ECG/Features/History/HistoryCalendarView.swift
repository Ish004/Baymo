import SwiftUI

/// Pure calendar maths for the history view.
nonisolated enum HistoryCalendar {
    /// The iPhone's own calendar: the week starts on the region's first day (Sunday in Indonesia and the US,
    /// Monday in much of Europe), as in Apple's Calendar app.
    static var displayCalendar: Calendar { .autoupdatingCurrent }

    static func dayIdentifier(_ day: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The days of the month containing `month`, with leading nils so the first day lines up under its weekday.
    static func grid(for month: Date, calendar: Calendar = .current) -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let days = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let weekday = calendar.component(.weekday, from: interval.start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        let dates = days.compactMap { day in
            calendar.date(byAdding: .day, value: day - 1, to: interval.start)
        }
        return Array(repeating: nil, count: leading) + dates
    }

    /// The most serious status recorded on `day`, or nil when nothing was recorded.
    static func worstStatus(on day: Date, in recordings: [RecordingEntry], calendar: Calendar = .current) -> RecordingStatus? {
        recordings
            .filter { calendar.isDate($0.date, inSameDayAs: day) }
            .map(\.status)
            .max { $0.severity < $1.severity }
    }

    /// Weekday initials starting from the calendar's first weekday.
    static func weekdaySymbols(calendar: Calendar = .current) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }
}

enum HistoryAudience {
    /// Two outcomes, no reasons.
    case parent
    /// All three statuses and the model's reasons.
    case doctor
}

/// Weekly history with a separate month calendar for choosing another date.
struct HistoryCalendarView<Header: View>: View {
    @Environment(DemoStore.self) private var store
    let audience: HistoryAudience
    @ViewBuilder var header: Header

    @State private var selectedDay = Calendar.current.startOfDay(for: Date.now)
    @State private var showCalendar = false
    @State private var showFacilitator = false
    /// Set by "Record now" after noting a sign: the recording flow opens once the note's sheet is gone.
    @State private var signToRecord: DiaryEntry?
    @State private var recordingForSign: Pick<DiaryEntry.ID>?
    @State private var entryToEdit: Pick<DiaryEntry.ID>?
    @State private var pendingDeletion: SavedEntryDeletion?
    @State private var filter = HistoryFilter.all
    @State private var entryToView: DiaryEntry?

    private var calendar: Calendar { HistoryCalendar.displayCalendar }

    var body: some View {
        // A native list, so the day's entries get the system's swipe actions, exactly as in the Journal.
        List {
            dayEntries
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(12)
        .scrollContentBackground(.hidden)
        // The design's soft teal glow: white at the top fading to mint, with the dot grid.
        .background { BaymoClinicalBackground(fillsPage: true, showsWave: false) }
        .safeAreaBar(edge: .top) {
            TimelineView(.everyMinute) { context in
                HistoryWeekStrip(now: context.date, selectedDay: $selectedDay)
                    .padding(.horizontal, 8).padding(.vertical, 12)
                    .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Calendar", systemImage: "calendar") { showCalendar = true }
                .accessibilityIdentifier("history.calendar")
            }
            if !calendar.isDateInToday(selectedDay) {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Today") { selectedDay = calendar.startOfDay(for: .now) }
                        .accessibilityIdentifier("history.today")
                }
            }
        }
        .sheet(isPresented: $showCalendar) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 16) {
                        HistoryMonthCalendar(selection: selectedDay, calendar: calendar, state: dayState) { day in
                            selectedDay = day
                            showCalendar = false
                        }
                        Text("Tap a day to see the details.").font(.caption).foregroundStyle(.secondary)
                        legend
                    }
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 22).padding(.bottom, 20)
                    .frame(maxWidth: .infinity)
                }
                .background(Color.baymoBackground)
                .navigationTitle("Calendar").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { showCalendar = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Today") {
                            selectedDay = calendar.startOfDay(for: .now)
                            showCalendar = false
                        }
                        .disabled(calendar.isDateInToday(selectedDay))
                        .accessibilityIdentifier("calendar.today")
                    }
                }
            }.presentationDetents([.large]).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showFacilitator) { FacilitatorPanel() }
        .sheet(item: $entryToEdit, onDismiss: recordNotedSign) { id in
            if let entry = store.diary.first(where: { $0.id == id.value }), entry.kind == .activity {
                ActivityEditor(entry: entry, title: entry.activityTitle, day: entry.startedAt)
            } else if let entry = store.diary.first(where: { $0.id == id.value }), entry.kind == .journal {
                JournalNoteEditor(day: entry.startedAt, entry: entry)
            } else {
                DiaryEntryEditor(entryID: id.value, onRecordNow: { signToRecord = $0 })
            }
        }
        .sheet(item: $entryToView) { SavedDiaryEntrySheet(entry: $0) }
        .fullScreenCover(item: $recordingForSign) { id in
            RecordingFlowView(diaryEntryID: id.value, startingNowWith: !(store.analyzer is CaptureOnlyAnalyzer) && store.startsAtSession ? store : nil)
        }
        .confirmDeletion($pendingDeletion, in: store)
    }

    private func recordNotedSign() {
        guard let entry = signToRecord else { return }
        signToRecord = nil
        recordingForSign = Pick(value: entry.id)
    }

    /// The day's mark in the month calendar: the same summary as the week strip.
    private func dayState(_ day: Date) -> DayCompletionState {
        let now = Date.now
        let isFuture = !calendar.isDateInToday(day) && day > now
        let plan = store.planDay(day, now: now)
        return .summarize(slots: plan.checks, extras: plan.extras, future: isFuture)
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 12) {
            legendItem(.complete)
            legendItem(.partial)
            legendItem(.changed)
            legendItem(.missed)
        }.font(.caption).foregroundStyle(.secondary).padding(.top, 8)
    }

    private func legendItem(_ state: DayCompletionState) -> some View {
        HStack(spacing: 8) { DayCompletionMark(state: state); Text(state.label) }
    }

    /// What the selected day shows: done checks and diary entries for the parent, everything for the doctor.
    private var dayItems: (all: [TimelineItem], shown: [TimelineItem], isFuture: Bool) {
        let now = Date.now
        var planDay = store.planDay(selectedDay, now: now)
        let block = store.block(containing: selectedDay, now: now)
        planDay.expected = planDay.expected > 0 ? planDay.expected : (block?.expected ?? 0)
        // The full day lives here, including planned checks that used to be on Home.
        let allItems = DayTimeline.items(day: planDay, diary: store.diary)
        let items = allItems.filter { item in
            guard audience == .parent || filter.includes(item) else { return false }
            if audience == .parent {
                switch item {
                case .check(let slot, _), .extra(let slot):
                    if case .done = slot.state { return true }
                    return false
                case .diary: return true
                }
            }
            return true
        }
        let isFuture = !calendar.isDate(selectedDay, inSameDayAs: now) && selectedDay > now
        return (allItems, items, isFuture)
    }

    /// The day's title and summary, above its entries.
    @ViewBuilder
    private var dayHeader: some View {
        let now = Date.now
        let day = dayItems
        let block = store.block(containing: selectedDay, now: now)
        if audience == .doctor {
            Picker("Entries", selection: $filter) {
                ForEach(HistoryFilter.allCases) { option in Text(option.title).tag(option) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("history.filter")
        }
        VStack(alignment: .leading, spacing: 8) {
            dayTitle(for: selectedDay)
                .font(.title3.bold())
                .accessibilityIdentifier("history.selectedDay")
                .contentShape(.rect)
                .onLongPressGesture(minimumDuration: 1) { if store.allowsDemoControls { showFacilitator = true } }
            let recorded = day.all.filter { item in
                switch item {
                case .check(let slot, _), .extra(let slot): if case .done = slot.state { return true }; return false
                case .diary: return false
                }
            }.count
            let dailyEntries = store.diaryEntries(on: selectedDay)
            if let summary = daySummary(checks: recorded,
                                        activities: dailyEntries.filter { $0.kind != .symptom }.count,
                                        symptoms: dailyEntries.filter { $0.kind == .symptom }.count) {
                Text(summary)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityIdentifier("history.daySummary")
            }
            if let block, block.end < calendar.startOfDay(for: now) {
                Text("\(block.done) of \(block.expected) checks")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }

    /// The day's entries: one inset-grouped section, the same white card with inset dividers as before.
    @ViewBuilder
    private var dayEntries: some View {
        let day = dayItems
        if day.shown.isEmpty {
            Section {
                VStack(spacing: 18) {
                    BaymoIllustration(name: "MotherProfile", height: 180)
                    Text(audience == .parent || filter == .all ? "Nothing logged" : "No entries for this filter").font(.title3.bold())
                    Text(audience == .parent || filter == .all ? "No checks, journal or symptoms on this day." : "Choose another filter or day to see more entries.").foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(24)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } header: {
                sectionHeader
            }
        } else {
            Section {
                ForEach(day.shown) { item in
                    HStack(alignment: .top, spacing: 12) {
                        Text(item.time, format: .dateTime.hour().minute()).font(.caption)
                            .foregroundStyle(.secondary).frame(width: 60, alignment: .leading).padding(.top, 2)
                        timelineRow(item, isFuture: day.isFuture)
                    }
                    .padding(.vertical, 6)
                    // Dividers start where the entry does, after the time column.
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 72 }
                    .listRowBackground(Color.baymoBackground)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { swipeActions(for: item) }
                }
            } header: {
                sectionHeader
            }
        }
    }

    /// The day's title and summary as the entries' section header: headers aren't clipped like rows,
    /// and it lines up with the large title.
    private var sectionHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            dayHeader
        }
        .foregroundStyle(Color(.label))
        .textCase(nil)
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 12, trailing: 0))
    }

    /// The same swipe actions as the Journal: Delete, and Edit for a diary entry. Deleting an ECG check asks first,
    /// as Delete Recording does on its detail, because the recording can't be made again.
    @ViewBuilder
    private func swipeActions(for item: TimelineItem) -> some View {
        if audience == .parent {
            switch item {
            case .check(let slot, _), .extra(let slot):
                if case .done(_, let id) = slot.state {
                    Button { pendingDeletion = .recording(id) } label: { Label("Delete", systemImage: "trash") }
                        .tint(.red)
                }
            case .diary(let entry):
                Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = .diary(entry) }
                Button("Edit", systemImage: "pencil") { entryToEdit = Pick(value: entry.id) }.tint(.accentColor)
            }
        }
    }

    /// "1 more ECG check to do" today; otherwise what was logged, in plain words, leaving out what's zero.
    private func daySummary(checks: Int, activities: Int, symptoms: Int) -> String? {
        let now = Date.now
        if audience == .parent, calendar.isDate(selectedDay, inSameDayAs: now) {
            let day = store.planDay(now, now: now)
            let done = day.checks.filter { if case .done = $0.state { return true }; return false }.count
            let remaining = max(0, day.expected - done)
            if remaining > 0 {
                return remaining == 1 ? String(localized: "1 more ECG check to do") : String(localized: "\(remaining) more ECG checks to do")
            }
        }
        var parts: [String] = []
        if checks > 0 { parts.append(checks == 1 ? String(localized: "1 ECG check") : String(localized: "\(checks) ECG checks")) }
        if activities > 0 { parts.append(activities == 1 ? String(localized: "1 activity") : String(localized: "\(activities) activities")) }
        if symptoms > 0 { parts.append(symptoms == 1 ? String(localized: "1 symptom") : String(localized: "\(symptoms) symptoms")) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    @ViewBuilder
    private func timelineRow(_ item: TimelineItem, isFuture: Bool) -> some View {
        switch item {
        case .check(let slot, let expected):
            slotRow(slot, kind: .check, expected: expected, isFuture: isFuture)
        case .extra(let slot):
            slotRow(slot, kind: .extra, expected: 0, isFuture: isFuture)
        case .diary(let entry):
            diaryItem(entry)
        }
    }

    @ViewBuilder
    private func slotRow(_ slot: DaySlot, kind: SlotKind, expected: Int, isFuture: Bool) -> some View {
        let title = CheckCopy.rowTitle(for: slot, kind: kind, expected: expected)
        if case .done(_, let id) = slot.state, let entry = store.recordings.first(where: { $0.id == id }) {
            NavigationLink {
                switch audience {
                case .parent: RecordingDetailView(entry: entry)
                case .doctor: DoctorRecordingDetailView(entry: entry)
                }
            } label: {
                row(entry, title: title)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("history.row")
            .contextMenu {
                if audience == .parent {
                    Button("Delete Recording", systemImage: "trash", role: .destructive) { pendingDeletion = .recording(entry.id) }
                }
            }
        } else {
            missedRow(slot, title: title, isFuture: isFuture)
        }
    }

    /// A noted sign. The parent can edit or delete it, from the menu or by holding the card.
    @ViewBuilder
    private func diaryItem(_ entry: DiaryEntry) -> some View {
        switch audience {
        case .doctor:
            DiaryEntryCard(entry: entry, audience: .doctor, showsCard: false)
        case .parent:
            Button { entryToView = entry } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.kind == .symptom ? "Symptoms" : entry.title).font(.headline).foregroundStyle(.primary)
                        if !entry.signs.isEmpty {
                            Text(entry.orderedSigns.map(\.shortTitle).joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if !entry.text.isEmpty { Text(entry.text).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    // Drawn like the list's own chevron on the check rows, so every row matches.
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }.contentShape(.rect)
            }.buttonStyle(.plain).accessibilityIdentifier("history.diaryRow")
                .contextMenu { diaryActions(entry) }
                .accessibilityAction(named: "Edit") { entryToEdit = Pick(value: entry.id) }
        }
    }

    @ViewBuilder
    private func diaryActions(_ entry: DiaryEntry) -> some View {
        Button("Edit", systemImage: "pencil") { entryToEdit = Pick(value: entry.id) }
        Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = .diary(entry) }
    }

    /// A check with no recording: missed, or still to come.
    private func missedRow(_ slot: DaySlot, title: String, isFuture: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                let state = slot.state == .missed ? String(localized: "Missed") : (isFuture ? String(localized: "Planned") : String(localized: "Not yet"))
                // An at-rest check has a reminder time, not a prescribed recording time.
                if slot.checkNumber != nil && (slot.state == .next || slot.state == .upcoming) {
                    Text(state).foregroundStyle(.secondary)
                } else {
                    Text("\(slot.time, format: .dateTime.hour().minute()) · \(state)")
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        // A plain row: the list section is already the card.
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("history.missedRow")
    }

    @ViewBuilder
    private func row(_ entry: RecordingEntry, title: String) -> some View {
        if audience == .parent {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ECG check").font(.headline).foregroundStyle(.primary)
                    // One marker only: the calendar's yellow dot, beside the status it explains, so every
                    // row's title stays in the same column.
                    HStack(spacing: 6) {
                        if entry.status.needsDoctor {
                            Circle().fill(Color.calendarChange).frame(width: 8, height: 8).accessibilityHidden(true)
                        }
                        Text("\(entry.status.parentShortTitle) · \(formattedDuration(entry.duration))")
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                // No chevron here: the list draws one for a row that opens another screen.
            }
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if entry.origin != .unknown { Text(entry.origin.title).font(.caption.weight(.medium)).foregroundStyle(.tint) }
                    DoctorStatusBadge(status: entry.status)
                    Label {
                        Text("\(entry.date, format: .dateTime.hour().minute()) · \(formattedDuration(entry.duration))")
                    } icon: { Image(systemName: entry.device.symbol) }.foregroundStyle(.secondary)
                }
                Spacer()
                if entry.hasNotes { Image(systemName: "note.text").foregroundStyle(.secondary).accessibilityLabel("Has notes") }
                // The list draws the chevron, and its section is already the card.
            }
        }
    }

}

extension HistoryCalendarView where Header == EmptyView {
    init(audience: HistoryAudience) {
        self.init(audience: audience) { EmptyView() }
    }
}

/// Parent view of one recording: the same result as after recording (urgency, what was seen, signs
/// and note), read-only.
struct RecordingDetailView: View {
    @Environment(DemoStore.self) private var store
    let entry: RecordingEntry
    @State private var findings = ResultFindings.loading
    @State private var pendingDeletion: SavedEntryDeletion?
    @State private var editsRecording = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // The live entry, so edits elsewhere show; falls back to the one passed in.
        let entry = store.recordings.first { $0.id == self.entry.id } ?? self.entry
        ScrollView {
            // The same order as the result screen: what the check showed, the full recording, then what the
            // parent noted. The analysis cards are for the team, so parents only see them with team tools on.
            VStack(alignment: .leading, spacing: 16) {
                RecordingOutcomeHeader(entry: entry)
                NavigationLink {
                    FullSignalView(entry: entry, showsFindings: entry.status == .abnormal)
                } label: {
                    DetailRow(title: entry.status == .abnormal ? "Where It Looked Different" : "See Full Recording",
                              subtitle: "The whole check · \(formattedDuration(entry.duration))",
                              symbol: "waveform.path.ecg.rectangle")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recording.fullSignal")
                notes(entry)
                if store.showsTeamTools {
                    if entry.status != .notAnalyzed {
                        WhatWeSawCard(findings: findings, childName: store.child.firstName, status: entry.status,
                            collapsesTrace: ResultUrgency.level(status: entry.status, diaryEntryID: entry.diaryEntryID, signs: entry.symptoms) == .asUsual)
                    }
                    if !store.hasDemoResult(for: entry) { AnalysisStatusCard(entry: entry) }
                    if entry.status != .notAnalyzed { NotADiagnosisCard(childName: store.child.firstName) }
                }
                Button("Delete Recording", systemImage: "trash", role: .destructive) { pendingDeletion = .recording(entry.id) }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.top, 8)
                    .accessibilityIdentifier("detail.delete")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .confirmDeletion($pendingDeletion, in: store) { dismiss() }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationTitle(entry.date.formatted(date: .abbreviated, time: .shortened))
        .navigationSubtitle(entry.device.title)
        .sheet(isPresented: $editsRecording) { RecordingNotesEditor(entryID: entry.id) }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: entry.id) {
            guard case .loading = findings else { return }
            let loaded = await ResultFindings.load(entry.id, store: store)
            if Task.isCancelled { return }
            findings = loaded
        }
    }

    /// What the parent noted with this check. As in Health and Contacts, the section is named in its header
    /// and Edit sits at the header's trailing edge, so it's clear what Edit changes.
    private func notes(_ entry: RecordingEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Symptoms & Notes").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Edit") { editsRecording = true }
                    .font(.body)
                    .accessibilityLabel("Edit symptoms and notes")
                    .accessibilityIdentifier("detail.editSymptoms")
            }
            .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 10) {
                if entry.notedSymptoms.isEmpty {
                    Text("No symptoms noted").foregroundStyle(.secondary)
                } else {
                    ForEach(entry.notedSymptoms) { symptom in
                        Label {
                            Text(symptom.shortTitle)
                        } icon: {
                            Image(systemName: symptom.symbol).foregroundStyle(.tint).frame(width: 28)
                        }
                    }
                }
                Divider().padding(.vertical, 4)
                Text(entry.notes.isEmpty ? "No notes added" : entry.notes)
                    .foregroundStyle(entry.notes.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("detail.note")
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
        }
        .padding(.top, 8)
    }

}

/// A value to hand to `.sheet(item:)` or `.fullScreenCover(item:)`.
private struct Pick<Value: Hashable>: Identifiable {
    let value: Value
    var id: Value { value }
}


/// Monday to Sunday, with each day's recording status. Empty weeks remain navigable;
/// paging preserves the selected weekday and updates the history timeline after settling.
private struct HistoryWeekStrip: View {
    @Environment(DemoStore.self) private var store
    let now: Date
    @Binding var selectedDay: Date
    private var calendar: Calendar { HistoryCalendar.displayCalendar }

    private var selectedWeek: Binding<Date> {
        Binding(get: { HistoryPeriod.week.start(of: selectedDay, calendar: calendar) }, set: { start in
            let offset = calendar.dateComponents([.day], from: HistoryPeriod.week.start(of: selectedDay, calendar: calendar),
                                                 to: calendar.startOfDay(for: selectedDay)).day ?? 0
            selectedDay = calendar.date(byAdding: .day, value: offset, to: start) ?? start
        })
    }

    var body: some View {
        HStack(spacing: 0) {
            Button { moveWeek(-1) } label: {
                Image(systemName: "chevron.left").font(.caption).frame(width: 28, height: 88).contentShape(.rect)
            }.accessibilityLabel("Previous week")
                .accessibilityIdentifier("history.previousWeek")
            HistoryDatePager(selection: selectedWeek, period: .week, calendar: calendar,
                             height: 88, identifier: "history.weekStrip") { start in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { offset in
                        let date = calendar.date(byAdding: .day, value: offset, to: start) ?? start
                        let plan = store.planDay(date, now: now)
                        dayButton((day: date, slots: plan.checks, extras: plan.extras))
                    }
                }
            }
            Button { moveWeek(1) } label: {
                Image(systemName: "chevron.right").font(.caption).frame(width: 28, height: 88).contentShape(.rect)
            }.accessibilityLabel("Next week")
                .accessibilityIdentifier("history.nextWeek")
        }.buttonStyle(.plain).foregroundStyle(.secondary)
    }

    private func moveWeek(_ offset: Int) {
        selectedDay = HistoryPeriod.week.adding(offset, to: selectedDay, calendar: calendar)
    }

    private func dayButton(_ day: DaySlots.Day) -> some View {
        Button {
            selectedDay = calendar.startOfDay(for: day.day)
        } label: {
            column(day.day, slots: day.slots, extras: day.extras)
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(day.day, slots: day.slots, extras: day.extras))
        .accessibilityAddTraits(isSelected(day.day) ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("history.day.\(Self.idFormatter.string(from: day.day))")
    }

    private static let idFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func isSelected(_ day: Date) -> Bool { calendar.isDate(day, inSameDayAs: selectedDay) }

    private func column(_ day: Date, slots: [DaySlot], extras: [DaySlot]) -> some View {
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let isFuture = !isToday && day > now
        let ringed = isToday && !isSelected(day)
        return VStack(spacing: 6) {
            Text(day, format: .dateTime.weekday(.narrow))
                .font(.caption.weight(isToday || ringed ? .bold : .regular))
                .foregroundStyle(isToday || ringed ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            Text(day, format: .dateTime.day())
                .font(.body.weight(isSelected(day) ? .semibold : .regular))
                .foregroundStyle(isSelected(day) ? AnyShapeStyle(Color(light: 0xFFFFFF, dark: 0x101D23)) : (isFuture ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)))
                .frame(width: 36, height: 36)
                .background {
                    if isSelected(day) {
                        Circle().fill(Color.calendarAccent)
                    }
                }
                .overlay {
                    if ringed {
                        Circle().strokeBorder(Color.calendarAccent, lineWidth: 1.5)
                    }
                }
            DayCompletionMark(state: .summarize(slots: slots, extras: extras, future: isFuture), size: DayCompletionMark.calendarSize)
        }
        .padding(.vertical, 2)
    }

    /// "Thursday 22 October, 2 checks, a change in the evening".
    private func label(_ day: Date, slots: [DaySlot], extras: [DaySlot]) -> Text {
        let name = Text(day, format: .dateTime.weekday(.wide).day().month(.wide))
        let isFuture = !calendar.isDate(day, inSameDayAs: now) && day > now
        if slots.isEmpty { return Text("\(name), no checks") }
        if isFuture { return Text("\(name), \(slots.count) checks planned") }
        var parts = [String(localized: "\(slots.count) checks")]
        parts += slots.compactMap(CheckCopy.note(for:))
        if !extras.isEmpty {
            // Inflection only runs through AttributedString; a plain String would read the markup aloud.
            parts.append(String(AttributedString(localized: "^[\(extras.count) extra recording](inflect: true)").characters))
        }
        return Text("\(name), \(parts.joined(separator: ", "))")
    }

    @ViewBuilder
    private func marker(_ state: SlotState) -> some View {
        switch state {
        case .done(changed: false, _): StatusMark(shape: .dot, color: .accentColor, size: 6)
        case .done(changed: true, _): StatusMark(shape: .diamond, color: .statusFix, size: 7)
        case .missed: StatusMark(shape: .ring, color: Color(.systemGray2), size: 6)
        case .next, .upcoming: StatusMark(shape: .ring, color: .accentColor, size: 6)
        }
    }
}

/// A navigation row: tinted symbol, title and detail, and a chevron. The same look as the result screen's rows.
struct DetailRow: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint).frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.baymoBackground, in: .rect(cornerRadius: 22))
        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
        .contentShape(.rect(cornerRadius: 22))
    }
}

/// Each day reserves its own status row, including days without a recording.
private struct HistoryMonthCalendar: View {
    let selection: Date
    let calendar: Calendar
    let state: (Date) -> DayCompletionState
    let onPick: (Date) -> Void

    @State private var month: Date
    @State private var choosingMonth = false
    @ScaledMetric(relativeTo: .body) private var numberHeight: CGFloat = 36
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    init(selection: Date, calendar: Calendar, state: @escaping (Date) -> DayCompletionState, onPick: @escaping (Date) -> Void) {
        self.selection = selection
        self.calendar = calendar
        self.state = state
        self.onPick = onPick
        _month = State(initialValue: HistoryPeriod.month.start(of: selection, calendar: calendar))
    }

    private var rowHeight: CGFloat { numberHeight + DayCompletionMark.calendarSize + 16 }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                monthArrow(-1)
                Spacer(minLength: 4)
                Button {
                    choosingMonth.toggle()
                } label: {
                    Text(month, format: .dateTime.month(.wide).year())
                        .font(.title3.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .foregroundStyle(.primary)
                .accessibilityHint("Choose a month and year")
                .accessibilityIdentifier("calendar.monthTitle")
                Spacer(minLength: 4)
                monthArrow(1)
            }
            if choosingMonth {
                MonthYearPicker(month: $month, calendar: calendar)
                    .frame(height: 216)
                Button("Done") { choosingMonth = false }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("calendar.monthDone")
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(Array(HistoryCalendar.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) { _, symbol in
                            Text(verbatim: symbol).font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .foregroundStyle(.secondary).padding(.horizontal, 6).padding(.vertical, 10)
                    .background(Color.calendarWeekdayBackground)
                    .accessibilityHidden(true)

                    let rows = (HistoryCalendar.grid(for: month, calendar: calendar).count + 6) / 7
                    HistoryDatePager(selection: $month, period: .month, calendar: calendar,
                                     height: CGFloat(rows) * rowHeight, identifier: "calendar.monthPages") { page in
                        LazyVGrid(columns: columns, spacing: 0) {
                            ForEach(Array(HistoryCalendar.grid(for: page, calendar: calendar).enumerated()), id: \.offset) { _, day in
                                if let day { dayCell(day) } else { Color.clear.frame(height: rowHeight) }
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                }
                .background(Color.baymoBackground)
                .clipShape(.rect(cornerRadius: 24))
                .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Color(.separator), lineWidth: 0.5) }
            }
        }
    }

    private func monthArrow(_ offset: Int) -> some View {
        Button {
            month = HistoryPeriod.month.adding(offset, to: month, calendar: calendar)
        } label: {
            Image(systemName: offset < 0 ? "chevron.backward" : "chevron.forward")
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .font(.subheadline).foregroundStyle(.secondary)
        .accessibilityLabel(offset < 0 ? "Previous month" : "Next month")
        .accessibilityIdentifier(offset < 0 ? "calendar.previousMonth" : "calendar.nextMonth")
    }

    private func dayCell(_ day: Date) -> some View {
        let selected = calendar.isDate(day, inSameDayAs: selection)
        let isToday = calendar.isDateInToday(day)
        let completion = state(day)
        return Button { onPick(day) } label: {
            VStack(spacing: 6) {
                Text(day, format: .dateTime.day())
                    .font(.body.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color(light: 0xFFFFFF, dark: 0x101D23) : (day > .now ? .secondary : .primary))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: numberHeight, minHeight: numberHeight)
                    .background {
                        if selected { Circle().fill(Color.calendarAccent) }
                        else if isToday { Circle().strokeBorder(Color.calendarAccent, lineWidth: 1.5) }
                    }
                DayCompletionMark(state: completion, size: DayCompletionMark.calendarSize)
            }
            .frame(maxWidth: .infinity, minHeight: rowHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).day().month(.wide).year()))
        .accessibilityValue(completion.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("calendar.day.\(HistoryCalendar.dayIdentifier(day))")
    }
}

/// The calendar title opens the system's localized month and year wheels for longer jumps.
private struct MonthYearPicker: UIViewRepresentable {
    @Binding var month: Date
    let calendar: Calendar

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.preferredDatePickerStyle = .wheels
        picker.datePickerMode = .yearAndMonth
        picker.calendar = calendar
        picker.locale = .autoupdatingCurrent
        picker.addAction(UIAction { [weak picker] _ in
            if let picker { month = HistoryPeriod.month.start(of: picker.date, calendar: calendar) }
        }, for: .valueChanged)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        if !calendar.isDate(picker.date, equalTo: month, toGranularity: .month) {
            picker.setDate(month, animated: false)
        }
    }
}
