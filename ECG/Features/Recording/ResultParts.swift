import SwiftUI

extension ResultFindings {
    /// The saved signal checked again and compared with the baseline, computed off the main actor.
    /// `.missing` when the entry has no stored signal.
    static func load(_ id: RecordingEntry.ID, store: DemoStore) async -> ResultFindings {
        guard store.recordings.first(where: { $0.id == id })?.status != .notAnalyzed else { return .missing }
        guard let recording = store.recording(for: id) else { return .missing }
        let baseline = store.baseline
        let made = await Task.detached(priority: .userInitiated) {
            RecordingFindings.make(recording: recording, quality: RecordingQualityCheck.evaluate(recording), baseline: baseline)
        }.value
        return .ready(made)
    }
}

/// What to do now: an icon, the title and one line.
struct UrgencyCard: View {
    let level: UrgencyLevel
    let childName: String

    var body: some View {
        let title = level.title
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                UrgencyIcon(level: level)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title.text)
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    Text(level.detail.text)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !title.isApproved {
                DraftBadge()
            }
        }
        .resultCard()
        .accessibilityElement(children: .combine)
    }
}

/// A coloured symbol per level; the symbol differs too, so colour is never the only signal.
struct UrgencyIcon: View {
    let level: UrgencyLevel

    var body: some View {
        let (symbol, color): (String, Color) = switch level {
        case .asUsual: ("checkmark.circle.fill", .green)
        case .contactDoctor: ("phone.circle.fill", .orange)
        case .getHelpNow: ("exclamationmark.triangle.fill", .red)
        }
        Image(systemName: symbol)
            .font(.system(size: 36))
            .foregroundStyle(color)
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)
    }
}

/// The look of a sign pill: symbol and short title, a checkmark in place of the symbol when picked.
struct SymptomPillLabel: View {
    let symptom: Symptom
    let isSelected: Bool

    var body: some View {
        PillLabel(title: symptom.shortTitle, symbol: symptom.symbol, isSelected: isSelected)
    }
}

/// A pill to pick: symbol and title, a checkmark in place of the symbol when picked.
struct PillLabel: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    /// One width for the symbol and the checkmark, so ticking a pill never changes its width and the row
    /// never reflows.
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 20

    var body: some View {
        HStack(spacing: 6) {
            // A checkmark replaces the symbol, so the state differs by shape as well as colour.
            Image(systemName: isSelected ? "checkmark" : symbol)
                .font(.subheadline.weight(isSelected ? .bold : .regular))
                .frame(width: iconWidth)
            Text(title)
                .font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .background(
            isSelected ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(Color.baymoCard),
            in: .capsule
        )
        .overlay {
            // The pills sit on a white card, so unpicked ones keep a thin outline.
            Capsule().stroke(
                isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.systemGray4)),
                lineWidth: isSelected ? 2 : 1
            )
        }
        .contentShape(.capsule)
    }
}

/// The grey card that says this is not a diagnosis.
struct NotADiagnosisCard: View {
    let childName: String

    var body: some View {
        let note = CareContent.notADiagnosis(childName: childName)
        let compared = CareContent.whatWeCompared(childName: childName)
        VStack(alignment: .leading, spacing: 8) {
            Text(compared.text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Label {
                Text(note.text)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            if !note.isApproved || !compared.isApproved {
                DraftBadge()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.systemGray5), in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }
}

/// One mark per scheduled check in History: filled dot recorded, amber diamond
/// done with a change, grey ring missed, accent ring still to come.
struct SlotStatusMark: View {
    let state: SlotState

    var body: some View {
        switch state {
        case .done(changed: false, _): StatusMark(shape: .dot, color: .accentColor, size: 6)
        case .done(changed: true, _): StatusMark(shape: .diamond, color: .statusFix, size: 7)
        case .missed: StatusMark(shape: .ring, color: Color(.systemGray2), size: 6)
        case .next, .upcoming: StatusMark(shape: .ring, color: .accentColor, size: 6)
        }
    }
}

/// Same wording and illustration hierarchy in the result and saved-recording details.
struct RecordingOutcomeHeader: View {
    @Environment(DemoStore.self) private var store
    let entry: RecordingEntry

    private var demo: Bool { store.hasDemoResult(for: entry) }
    private var title: String {
        switch entry.status {
        case .notAnalyzed: store.storageProblem != nil ? "Recording captured" : demo ? "All looks good" : "Recording saved"
        case .noChange: "All looks good"
        case .abnormal: "Changes detected"
        case .unsure: "Unable to determine"
        }
    }
    private var detail: String {
        switch entry.status {
        case .notAnalyzed:
            if demo { "This check matches \(store.child.firstName)'s usual heart rhythm." }
            else if store.analysisEngine == nil { "Your ECG is saved on this phone. It has not been compared with your child's baseline." }
            else { "Your ECG is saved on this phone. Request analysis below to compare it with the selected baseline." }
        case .noChange: "This recording matches \(store.child.firstName)'s usual heart rhythm."
        case .abnormal: "\(store.child.firstName)'s heart rhythm looked different from usual in this recording. This isn’t a diagnosis. A doctor will tell you what it means."
        case .unsure: "Try to record again or call the doctor if this keeps occurring."
        }
    }
    var body: some View {
        VStack(spacing: 8) {
            ResultIllustration(status: entry.status, demo: demo)
                .padding(.top, entry.status == .abnormal ? 0 : 20)
                .padding(.bottom, 12)
            Text(title).font(.title.bold()).accessibilityIdentifier("recording.savedTitle")
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
            // A simulated check reads like a real one: the demo is never labelled for the parent.
            if entry.origin != .simulated && entry.status == .notAnalyzed {
                Text(store.analysisEngine == nil
                     ? "Automatic ECG analysis is not connected yet."
                     : "First minute only. The comparison is not a diagnosis.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }
}

struct NextCheckSummary: View {
    @Environment(DemoStore.self) private var store
    @ViewBuilder var body: some View {
        let day = store.planDay(.now, now: .now)
        let remaining = max(0, day.expected - day.checks.filter { if case .done = $0.state { return true }; return false }.count)
        if remaining > 0 {
            Label(remaining == 1 ? String(localized: "One more check today") : String(localized: "\(remaining) more checks today"), systemImage: "calendar.badge.clock").font(.subheadline).foregroundStyle(.secondary)
        } else if let next = PlanChecks.nextRecordingDay(after: Calendar.current.startOfDay(for: .now), plans: store.plans) {
            Label("Next check: \(next, format: .dateTime.weekday(.wide).day().month(.abbreviated))", systemImage: "calendar.badge.clock")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
