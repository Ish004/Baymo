import SwiftUI

struct CardBackground: ViewModifier {
    var cornerRadius: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.baymoCard, in: .rect(cornerRadius: cornerRadius))
    }
}

/// Captures the exact saved item before a swipe, menu or detail screen asks for confirmation.
enum SavedEntryDeletion {
    case recording(UUID), activity(UUID), entry(UUID)

    static func diary(_ entry: DiaryEntry) -> Self {
        entry.kind == .activity ? .activity(entry.id) : .entry(entry.id)
    }

    var question: LocalizedStringKey {
        switch self {
        case .recording: "Delete this recording?"
        case .activity: "Delete this activity?"
        case .entry: "Delete this entry?"
        }
    }

    var actionTitle: LocalizedStringKey {
        switch self {
        case .recording: "Delete Recording"
        case .activity: "Delete Activity"
        case .entry: "Delete Entry"
        }
    }
}

extension View {
    func confirmDeletion(_ pending: Binding<SavedEntryDeletion?>, in store: DemoStore,
                         onDelete: @escaping () -> Void = {}) -> some View {
        alert(pending.wrappedValue?.question ?? "", isPresented: Binding(
            get: { pending.wrappedValue != nil },
            set: { if !$0 { pending.wrappedValue = nil } }
        ), presenting: pending.wrappedValue) { target in
            Button(target.actionTitle, role: .destructive) {
                switch target {
                case .recording(let id): store.deleteRecording(id)
                case .activity(let id), .entry(let id): store.deleteDiaryEntry(id)
                }
                onDelete()
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It can't be undone.")
        }
    }

    func card(cornerRadius: CGFloat = 20) -> some View {
        modifier(CardBackground(cornerRadius: cornerRadius))
    }

    /// The app's single screen background. Fills the whole screen even when the content is narrow.
    func screenBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .scrollContentBackground(.hidden)
            .background { BaymoBackground() }
    }

    /// The screen's main action: a filled capsule with a consistent touch target.
    /// The fill is `baymoButton` unless a screen passes its own (red for Call 119, yellow for a doctor check).
    func wideProminentButton(tint: Color = .baymoButton) -> some View {
        buttonStyle(.glassProminent)
            .tint(tint)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    /// A secondary action using the system Liquid Glass treatment.
    func wideButton() -> some View {
        buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    /// Symptoms and the journal keep their primary action above the home indicator.
    func loggingFooter(@ViewBuilder content: () -> some View) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) { content() }
                .padding(.horizontal, 24).padding(.vertical, 12)
                .background(Color.baymoBackground.ignoresSafeArea(edges: .bottom))
        }
    }

    /// Pins the screen's actions to the bottom on a Liquid Glass bar. Content scrolls underneath.
    func actionBar(@ViewBuilder _ content: () -> some View) -> some View {
        safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                content()
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 12)
        }
    }
}

/// Marks medical wording that RSAB has not approved yet.
/// Hidden unless the facilitator turns "Show draft badges" on.
struct DraftBadge: View {
    @Environment(DemoStore.self) private var store

    var body: some View {
        if store.showDraftBadges {
            badge
        }
    }

    private var badge: some View {
        Label {
            Text("Draft — not approved by RSAB")
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.orange.opacity(0.15), in: .capsule)
    }
}

/// Parent-facing status: icon plus text, never colour alone.
struct ParentStatusLabel: View {
    let status: RecordingStatus
    var short = false

    var body: some View {
        Label {
            Text(short ? status.parentShortTitle : status.parentTitle)
        } icon: {
            Image(systemName: status.parentSymbol)
                .foregroundStyle(status.parentColor)
        }
    }
}

/// Doctor-facing status with all three outcomes.
struct DoctorStatusBadge: View {
    let status: RecordingStatus

    var body: some View {
        Label(status.doctorTitle, systemImage: status.doctorSymbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(status.doctorColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(status.doctorColor.opacity(0.15), in: .capsule)
    }
}

struct EmergencyToolbarButton: ToolbarContent {
    var placement: ToolbarItemPlacement = .topBarTrailing
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: placement) {
            Button("Get Help", systemImage: "staroflife.fill", action: action)
                .tint(.red)
                .accessibilityIdentifier("toolbar.emergency")
        }
    }
}

func formattedDuration(_ seconds: TimeInterval) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
}

func dayTitle(for date: Date) -> Text {
    let calendar = Calendar.current
    // "Today, 20 November": the date always shows, so a parent never has to work it out.
    let day = date.formatted(.dateTime.day().month(.wide))
    if calendar.isDateInToday(date) { return Text("Today, \(day)") }
    if calendar.isDateInYesterday(date) { return Text("Yesterday, \(day)") }
    return Text(date, format: .dateTime.weekday(.wide).day().month(.wide))
}
