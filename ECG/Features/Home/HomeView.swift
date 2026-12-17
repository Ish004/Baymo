import SwiftUI

/// Today: the check card fills the screen above the two tiles. Banners push it down and Today scrolls.
struct HomeView: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    /// The tab bar's selection: a pending recording start brings Home forward.
    @Binding var tab: AppTab
    @Binding var showProfile: Bool

    /// How the recording flow opens.
    private enum FlowStart: Hashable, Identifiable {
        /// Straight at the device's first step: the session for the vest.
        case now
        case getReady
        /// Recording while a noted sign is happening.
        case fromNote(DiaryEntry.ID)

        var id: Self { self }
    }

    @State private var flowStart: FlowStart?
    @State private var noteEntryPoint: NoteEntryPoint?
    /// Set by "Record now" after noting a sign: the recording flow opens once the note's sheet is gone.
    @State private var signToRecord: DiaryEntry?
    /// The Symptoms and Journal tiles' height, so the main card can keep its full height.
    @State private var quickActionsHeight: CGFloat = 130

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                GeometryReader { geometry in
                    let compact = geometry.size.height < 650 || textSize.isAccessibilitySize
                    let spacing: CGFloat = compact ? 12 : 20
                    // The card keeps the height it has with no banners: the screen minus the two tiles.
                    // A banner pushes everything down and Today scrolls; the card never shrinks.
                    // The height between the bars, so with no banner everything fits on one screen.
                    let cardHeight = max(compact ? 260 : 340, geometry.size.height - quickActionsHeight - spacing - 26)
                    ScrollView {
                        VStack(spacing: spacing) {
                            HomeBanners(now: context.date, compact: compact) { noteEntryPoint = .journal }
                            HomeActionCard(now: context.date, onAction: perform)
                                .frame(height: cardHeight)
                            HomeQuickActions(primaryAction: store.homeAction(at: context.date), compact: compact, onAction: perform)
                                .fixedSize(horizontal: false, vertical: true)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { quickActionsHeight = $0 }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    // Always bounces, like Settings: the scroll view then owns every drag, so dragging across
                    // the card never counts as a tap and starts a check.
                    .scrollBounceBehavior(.always)
                    .accessibilityIdentifier("home.scroll")
                }
                // The system navigation bar, as on History: its buttons sit in exactly the same place.
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Text(context.date, format: .dateTime.weekday(.wide).day().month(.abbreviated).year())
                            .font(.body.weight(.semibold)).foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showProfile = true } label: {
                            if let photo = store.child.photo {
                                ChildAvatar(photo: photo, size: 30)
                            } else {
                                Image(systemName: "person.fill")
                            }
                        }
                        .accessibilityLabel("Child profile")
                        .accessibilityIdentifier("home.profile")
                    }
                }
            }
            .background(Color.baymoBackground)
            .navigationBarTitleDisplayMode(.inline)
            // Profile is pushed inside Today, so the tab bar and Get Help stay in reach.
            .navigationDestination(isPresented: $showProfile) { ProfileView() }
        }
        .fullScreenCover(item: $flowStart) { start in
            switch start {
            case .now: RecordingFlowView(startingNowWith: store)
            case .getReady: RecordingFlowView()
            case .fromNote(let id):
                RecordingFlowView(diaryEntryID: id, startingNowWith: !(store.analyzer is CaptureOnlyAnalyzer) && store.startsAtSession ? store : nil)
            }
        }
        .sheet(item: $noteEntryPoint, onDismiss: recordNotedSign) { entryPoint in
            if entryPoint == .journal {
                JournalView(day: .now)
            } else {
                NoteSignFlowView() { entry in signToRecord = entry }
            }
        }
        .onChange(of: store.pendingRecordingStart, initial: true) { _, pending in
            guard pending else { return }
            store.pendingRecordingStart = false
            tab = .home
            startCheck()
        }
        .onChange(of: store.pendingJournalStart, initial: true) { _, pending in
            guard pending else { return }
            store.pendingJournalStart = false
            tab = .home
            noteEntryPoint = .journal
        }
    }

    private func perform(_ action: HomeAction) {
        switch action {
        case .recording: startCheck()
        case .symptoms: noteEntryPoint = .symptoms
        case .journal: noteEntryPoint = .journal
        }
    }

    /// With the vest past its guided recordings, the session's check replaces Get ready.
    private func startCheck() {
        flowStart = .getReady
    }

    /// "Record now" after noting a sign: a normal recording, linked to the entry.
    private func recordNotedSign() {
        guard let entry = signToRecord else { return }
        signToRecord = nil
        flowStart = .fromNote(entry.id)
    }
}

/// The suggestion is navigation only: it never infers symptoms or changes the doctor's plan.
enum HomeAction: String, CaseIterable, Identifiable {
    case recording, symptoms, journal
    var id: Self { self }

    var title: String {
        switch self {
        case .recording: String(localized: "Start ECG Check")
        case .symptoms: String(localized: "Symptoms")
        case .journal: String(localized: "Journal")
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .recording: "home.start"
        case .symptoms: "home.noteSign"
        case .journal: "home.journal"
        }
    }

    var symbol: String {
        switch self {
        case .recording: "waveform.path.ecg"
        case .symptoms: "waveform.path.ecg.magnifyingglass"
        case .journal: "square.and.pencil"
        }
    }


}

extension DemoStore {
    /// ECG remains the main action, including between checks and after today's plan is complete.
    func homeAction(at now: Date) -> HomeAction { .recording }

    func homeChecksComplete(at now: Date) -> Bool {
        let day = planDay(now, now: now)
        return day.expected > 0 && day.checks.filter {
            if case .done = $0.state { return true }
            return false
        }.count >= day.expected
    }

    func showsJournalBanner(at now: Date) -> Bool {
        let calendar = Calendar.current
        guard calendar.component(.hour, from: now) >= 19, !hasJournalNote(on: now) else { return false }
        return preferences.journalBannerDismissedOn.map { !calendar.isDate($0, inSameDayAs: now) } ?? true
    }

    func hasJournalNote(on day: Date) -> Bool {
        diaryEntries(on: day).contains { $0.kind == .journal && (!$0.text.isEmpty || !$0.medicine.isEmpty) }
    }

    func homeFollowUp(at now: Date) -> RecordingEntry? {
        let latest = recordings.filter {
            $0.status.needsDoctor && $0.date > lastVisit && $0.date <= now
        }.max { $0.date < $1.date }
        return latest?.id == preferences.dismissedFollowUpRecordingID ? nil : latest
    }

    func homeLatestRecording(at now: Date) -> RecordingEntry? {
        recordings.filter { Calendar.current.isDate($0.date, inSameDayAs: now) && $0.date <= now }
            .max { $0.date < $1.date }
    }

}

private struct HomeActionCard: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    let now: Date
    let onAction: (HomeAction) -> Void
    private var complete: Bool { store.homeChecksComplete(at: now) }

    var body: some View {
        VStack {
            Button { onAction(.recording) } label: {
                ViewThatFits(in: .vertical) {
                    cardContent(showsIllustration: true, showsDetail: true, showsHint: complete)
                    cardContent(showsIllustration: false, showsDetail: true, showsHint: complete)
                    cardContent(showsIllustration: false, showsDetail: true, showsHint: false)
                    cardContent(showsIllustration: false, showsDetail: false, showsHint: false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    LinearGradient(
                        colors: complete
                            ? [Color(light: 0xFFFFFF, dark: 0x19292E), Color(light: 0xEDF4F4, dark: 0x203438)]
                            : [Color(light: 0xF7FCFC, dark: 0x182E34), Color(light: 0xD3EEF0, dark: 0x19494F)],
                        startPoint: .top, endPoint: .bottom
                    )
                    Image(complete ? "HomeCheckDoneWaves" : "HomeCheckDueWaves")
                        .resizable()
                        .opacity(colorScheme == .dark ? 0.12 : 1)
                        .accessibilityHidden(true)
                }
                .clipShape(.rect(cornerRadius: 24))
                .overlay {
                    RoundedRectangle(cornerRadius: 24)
                        .strokeBorder(Color(light: 0xFFFFFF, dark: 0x365259).opacity(0.9), lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.05), radius: 3, y: 1)
                .shadow(color: Color(light: 0x23464D, dark: 0x000000).opacity(0.13), radius: 12, y: 5)
                .contentShape(.rect(cornerRadius: 24))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start ECG Check")
            .accessibilityValue("\(headline). \(scheduleLine)")
            .accessibilityIdentifier("home.start")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.hero.recording")
    }

    private func cardContent(showsIllustration: Bool, showsDetail: Bool, showsHint: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsHint {
                Text("If \(store.child.firstName) has any symptoms, you can do another check")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if showsIllustration {
                GeometryReader { space in
                    let height = min(space.size.height, 265)
                    if complete {
                        BaymoIllustration(name: "HomeChecksComplete", height: height)
                            .frame(maxHeight: .infinity)
                    } else {
                        BaymoIllustration(name: "MotherVest", height: height)
                            .mask(LinearGradient(stops: [.init(color: .black, location: 0.88), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                            .frame(maxHeight: .infinity)
                    }
                }
                .frame(minHeight: 80)
            }
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(headline).font(.title2.bold()).foregroundStyle(.primary)
                    if showsDetail {
                        Text(scheduleLine).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !complete {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 26, weight: .medium))
                        // In dark mode the accent turns light teal, so the arrow turns dark to keep its contrast.
                        .foregroundStyle(Color(light: 0xFFFFFF, dark: 0x062B2E))
                        .frame(width: 52, height: 52)
                        .glassEffect(.regular.tint(.baymoButton), in: .circle)
                        .accessibilityHidden(true)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 20)
    }

    private var headline: String {
        if complete { return String(localized: "Done for today") }
        return String(localized: "Start ECG Check")
    }

    private var scheduleLine: String {
        if store.chosenDevice == .otherDevice { return String(localized: "Add a recording from your device.") }
        if complete, let next = PlanChecks.nextRecordingDay(after: Calendar.current.startOfDay(for: now), plans: store.plans) {
            if Calendar.current.isDate(next, inSameDayAs: Calendar.current.date(byAdding: .day, value: 1, to: now)!) {
                return String(localized: "Next check: tomorrow")
            }
            return String(localized: "Next check: \(next, format: .dateTime.weekday(.wide).day().month(.abbreviated))")
        }
        let day = store.planDay(now, now: now)
        if !complete, store.homeLatestRecording(at: now) != nil,
           let check = day.checks.first(where: {
               if case .done = $0.state { return false }
               return true
           }), let number = check.checkNumber {
            return String(localized: "Let’s do check \(number) of \(day.expected), \(store.plan.durationMinutes) minutes")
        }
        switch store.nextCheck(at: now) {
        case .due: return String(localized: "About \(store.plan.durationMinutes) minutes")
        case .snoozed(let until): return String(localized: "Reminder postponed until \(until, format: .dateTime.hour().minute())")
        case .setTime(let time, _): return String(localized: "Next check: \(time, format: .dateTime.weekday(.abbreviated).hour().minute())")
        case .remainingToday(let count, let reminder):
            if store.homeLatestRecording(at: now) == nil {
                return String(localized: "About \(store.plan.durationMinutes) minutes")
            }
            if let reminder { return String(localized: "Reminder set at \(reminder, format: .dateTime.hour().minute())") }
            return String(localized: "\(count) checks today · \(store.plan.durationMinutes) min each")
        case .doneToday(let next), .notRecordingDay(let next):
            if let next { return String(localized: "Next check: \(next, format: .dateTime.weekday(.wide).day().month(.abbreviated))") }
            return String(localized: "No further checks scheduled")
        case .block(let done, let expected, let unit): return CheckCopy.blockLine(done: done, expected: expected, unit: unit)
        case .planEnded: return String(localized: "Your recording plan has ended. Check with your care team.")
        }
    }
}

private struct HomeBanners: View {
    @Environment(DemoStore.self) private var store
    let now: Date
    let compact: Bool
    let openJournal: () -> Void

    var body: some View {
        if let entry = store.homeFollowUp(at: now) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "stethoscope").font(.title3).foregroundStyle(Color(light: 0xA36500, dark: 0xFFD776))
                NavigationLink { RecordingDetailView(entry: entry) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Has \(store.child.firstName) seen a doctor?").font(.subheadline.bold())
                        if !compact {
                            Text("\(store.child.firstName)'s last check looked different from usual.").font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain)
                Button("Dismiss", systemImage: "xmark") { store.preferences.dismissedFollowUpRecordingID = entry.id }
                    .accessibilityIdentifier("home.followUp.dismiss")
                    .labelStyle(.iconOnly).foregroundStyle(.secondary).frame(minWidth: 44, minHeight: 44)
            }
            // Yellow already means "a change was found" (results, History), so the reminder carries the same tint.
            .padding(16).background(Color(light: 0xFFFBEB, dark: 0x3A2E17), in: .rect(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color(light: 0xFFE9A3, dark: 0x5C4A1F), lineWidth: 0.75))
        }
        if store.showsJournalBanner(at: now) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    if !compact {
                        Label("TONIGHT", systemImage: "moon.stars.fill").font(.caption.weight(.medium)).foregroundStyle(Color(light: 0x6353CB, dark: 0xB6AAFF))
                    }
                    Text("How was \(store.child.firstName)'s day?").font(.subheadline.bold())
                    if !compact {
                        Text("Add sleep, meal, medicine times and activities that \(store.child.firstName) has done today.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button("Log the Day", action: openJournal).buttonStyle(.bordered).tint(Color(light: 0x6353CB, dark: 0xB6AAFF)).buttonBorderShape(.capsule)
                        .accessibilityIdentifier("home.journalBanner")
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button("Dismiss", systemImage: "xmark") { store.preferences.journalBannerDismissedOn = now }
                    .accessibilityIdentifier("home.journalBanner.dismiss")
                    .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
            }.padding(16).background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
        }
    }
}

/// The two other actions remain visible below the flexible ECG card.
private struct HomeQuickActions: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let primaryAction: HomeAction
    let compact: Bool
    let onAction: (HomeAction) -> Void

    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 18))
        layout {
            ForEach(HomeAction.allCases.filter { $0 != primaryAction }) { action in
                Button { onAction(action) } label: {
                    let content = (compact || textSize.isAccessibilitySize) ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    content {
                        Image(systemName: action.symbol)
                            .font(.system(size: 23, weight: .regular)).foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(action == .recording ? "ECG" : action.title)
                                .font(.body.weight(.semibold)).foregroundStyle(.primary)
                            if !compact {
                                Text(subtitle(action))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, minHeight: (compact || textSize.isAccessibilitySize) ? 44 : 107, alignment: .leading)
                    .padding(12)
                    .background(.linearGradient(colors: [.baymoCard, .baymoSurface], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 22))
                    .contentShape(.rect(cornerRadius: 22))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(action.accessibilityIdentifier)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.quickActions")
    }

    private func subtitle(_ action: HomeAction) -> LocalizedStringKey {
        switch action {
        case .recording: "Record a heart check"
        case .symptoms: "Log how your child feels"
        case .journal: "Note how the day went"
        }
    }

}

extension PartOfDay {
    /// "morning", for sentences.
    var noun: String {
        switch self {
        case .morning: String(localized: "morning")
        case .afternoon: String(localized: "afternoon")
        case .evening: String(localized: "evening")
        }
    }

    var title: String {
        switch self {
        case .morning: String(localized: "Morning")
        case .afternoon: String(localized: "Afternoon")
        case .evening: String(localized: "Evening")
        }
    }

    /// The session screen's title.
    var checkTitle: String {
        switch self {
        case .morning: String(localized: "Morning check")
        case .afternoon: String(localized: "Afternoon check")
        case .evening: String(localized: "Evening check")
        }
    }

    /// Home's Start button.
    var startTitle: String {
        switch self {
        case .morning: String(localized: "Start morning check")
        case .afternoon: String(localized: "Start afternoon check")
        case .evening: String(localized: "Start evening check")
        }
    }
}

#Preview {
    HomeView(tab: .constant(.home), showProfile: .constant(false))
        .environment(DemoStore())
}
