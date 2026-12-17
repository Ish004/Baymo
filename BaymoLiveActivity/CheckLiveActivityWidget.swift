import ActivityKit
import SwiftUI
import WidgetKit

/// The ECG check while it records: Lock Screen, Dynamic Island and StandBy.
struct CheckLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CheckActivityAttributes.self) { context in
            CheckLockScreenView(context: context)
                .activityBackgroundTint(context.state.darkMode ? .baymoNight : .white)
                .activitySystemActionForegroundColor(context.state.darkMode ? .white : .baymoInk)
        } dynamicIsland: { context in
            let look = CheckLook(context: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: look.symbol)
                        .font(.title2)
                        .foregroundStyle(look.tint)
                        .padding(.leading, 10)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if let countdown = look.countdown {
                            Countdown(range: countdown).font(.title2.bold())
                        } else if look.saved {
                            Image(systemName: "checkmark.circle.fill").font(.title2)
                                .accessibilityLabel("Saved")
                        }
                    }
                    .foregroundStyle(look.tint)
                    .padding(.trailing, 10)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    // One left edge for every line, the same order as the Lock Screen card.
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Baymo · \(context.attributes.childName)'s ECG check")
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(look.title).font(.headline).lineLimit(1)
                        Text(look.message).font(.subheadline).foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if let countdown = look.countdown {
                            ProgressView(timerInterval: countdown, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                                .tint(look.tint)
                                .padding(.top, 8)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Inset from the island's rounded sides, so the first letters are never cut off.
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                }
            } compactLeading: {
                Image(systemName: look.symbol).foregroundStyle(look.tint)
            } compactTrailing: {
                if let countdown = look.countdown {
                    Countdown(range: countdown)
                        .frame(maxWidth: 44)
                        .foregroundStyle(look.tint)
                } else {
                    Image(systemName: look.needsAttention ? "exclamationmark" : "checkmark")
                        .foregroundStyle(look.tint)
                }
            } minimal: {
                Image(systemName: look.symbol).foregroundStyle(look.tint)
            }
            .keylineTint(look.tint)
        }
    }
}

/// Follows Baymo's Dark mode setting, not the iPhone's, and stays dark on the dimmed Always-On display.
/// The Dynamic Island is always black.
private struct CheckLockScreenView: View {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    let context: ActivityViewContext<CheckActivityAttributes>
    private static let finished = Date.distantPast...Date.distantPast.addingTimeInterval(1)
    private static let notStarted = Date.distantFuture.addingTimeInterval(-1)...Date.distantFuture

    var body: some View {
        let look = CheckLook(context: context)
        let light = !context.state.darkMode && !isLuminanceReduced
        let ink: Color = light ? .baymoInk : .white
        let tint = light ? Color.baymoTealInk : .baymoTeal
        let strip = look.strip(light: light)
        let onStrip = look.onStrip(light: light)
        let barTint = look.needsAttention ? strip : tint
        // Every state has the same layout, so the card keeps its size when a warning comes and goes.
        // The strip is like the recording screen's warning: a solid colour with the icon on it.
        HStack(spacing: 0) {
            Image(systemName: look.symbol)
                .font(.title3)
                .foregroundStyle(onStrip)
                .frame(width: 44)
                .frame(maxHeight: .infinity)
                .background(strip)
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    // Which app and which check, on every state, across the whole card so it never shortens.
                    // A status pill joins it when something needs the parent.
                    HStack(spacing: 6) {
                        Image(systemName: "heart.fill").foregroundStyle(tint).accessibilityHidden(true)
                        Text("Baymo · \(context.attributes.childName)'s ECG check")
                            .foregroundStyle(ink.opacity(0.7))
                            .lineLimit(1)
                        if let label = look.label {
                            Text(label)
                                .font(.caption2.bold())
                                .foregroundStyle(onStrip)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(strip, in: .capsule)
                                .fixedSize()
                        }
                    }
                    .font(.caption)
                    .frame(height: 22, alignment: .leading)
                    // The time sits beside the title only, so the message gets the full width and is never cut off.
                    // A fixed height keeps the card the same size with or without the time.
                    HStack(alignment: .center, spacing: 14) {
                        Text(look.title).font(.headline).foregroundStyle(ink).lineLimit(1)
                        Spacer(minLength: 8)
                        if let countdown = look.countdown {
                            Countdown(range: countdown)
                                .font(.title.bold())
                                .foregroundStyle(look.needsAttention ? ink : tint)
                                .frame(maxWidth: 96, alignment: .trailing)
                        } else if look.saved {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title)
                                .foregroundStyle(tint)
                                .accessibilityLabel("Saved")
                        }
                    }
                    .frame(height: 34)
                    Text(look.message).font(.subheadline).foregroundStyle(ink.opacity(0.8))
                        .lineLimit(2, reservesSpace: true)
                }
                // Always the timer kind, which is a little taller than a plain bar.
                // Full once the recording is done; empty when it has to start again.
                ProgressView(timerInterval: look.countdown ?? (look.needsAttention ? Self.notStarted : Self.finished),
                             countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(barTint)
            }
            .padding(16)
        }
        // A pale tint for the whole card comes out saturated, so the pink is drawn here instead.
        .background(light && look.pause != nil ? Color.baymoBlush : .clear)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What every presentation shows. Once stale, Baymo was paused before it could finish: the parent needs to open it.
private struct CheckLook {
    let title: String
    let message: String
    let countdown: ClosedRange<Date>?
    let needsAttention: Bool
    let saved: Bool
    /// Disconnected or stopped: red, because the recording isn't running, unlike a yellow warning while it records.
    let pause: CheckActivityAttributes.Pause?

    init(context: ActivityViewContext<CheckActivityAttributes>) {
        let state = context.state
        saved = state.saved
        if context.isStale, state.countdown != nil {
            title = "Open Baymo"
            message = "Open Baymo to finish the check and save the ECG."
            countdown = nil
            needsAttention = true
            pause = nil
        } else {
            title = state.title
            message = state.message
            countdown = state.countdown
            needsAttention = state.needsAttention
            pause = state.pause
        }
    }

    var symbol: String {
        switch pause {
        case .electrode: "waveform.slash"
        case .vest: "antenna.radiowaves.left.and.right.slash"
        case .stopped: "stop.fill"
        case nil: needsAttention ? "exclamationmark.triangle.fill" : "waveform.path.ecg"
        }
    }

    /// The pill above the title. Nil shows the check's name.
    var label: String? {
        switch pause {
        case .electrode, .vest: "Not recording"
        case .stopped: "Stopped"
        case nil: needsAttention ? "Attention" : nil
        }
    }

    /// The left strip and the pill.
    func strip(light: Bool) -> Color {
        if pause != nil { return light ? .baymoRose : .baymoWine }
        return needsAttention ? .baymoAttention : .baymoTeal
    }

    func onStrip(light: Bool) -> Color {
        if pause != nil { return light ? .baymoRed : .baymoCoral }
        return .black
    }

    /// The Dynamic Island, which is always black.
    var tint: Color { pause != nil ? .baymoCoral : needsAttention ? .baymoAttention : .baymoTeal }
}

private struct Countdown: View {
    let range: ClosedRange<Date>

    var body: some View {
        Text(timerInterval: range, countsDown: true)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
    }
}

private extension Color {
    static let baymoNight = Color(red: 0x10 / 255, green: 0x1D / 255, blue: 0x23 / 255)
    static let baymoTeal = Color(red: 0x54 / 255, green: 0xD9 / 255, blue: 0xDB / 255)
    static let baymoAttention = Color(red: 0xFF / 255, green: 0xDD / 255, blue: 0x45 / 255)
    static let baymoInk = Color(red: 0x17 / 255, green: 0x3B / 255, blue: 0x48 / 255)
    /// Baymo teal is too faint on white.
    static let baymoTealInk = Color(red: 0x00 / 255, green: 0x91 / 255, blue: 0x9E / 255)
    /// Disconnected or stopped, from the recording screen's disconnected page: a soft pink card,
    /// a deeper pink strip, and the illustration's red only for the icon and pill.
    static let baymoBlush = Color(red: 0xFF / 255, green: 0xEF / 255, blue: 0xEF / 255)
    static let baymoRose = Color(red: 0xFF / 255, green: 0xD6 / 255, blue: 0xD6 / 255)
    static let baymoRed = Color(red: 0xE1 / 255, green: 0x20 / 255, blue: 0x19 / 255)
    /// The same on the navy card and in the Dynamic Island.
    static let baymoWine = Color(red: 0x4D / 255, green: 0x1F / 255, blue: 0x22 / 255)
    static let baymoCoral = Color(red: 0xFF / 255, green: 0x6B / 255, blue: 0x63 / 255)
}
