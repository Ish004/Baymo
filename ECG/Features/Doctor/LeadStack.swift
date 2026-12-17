import SwiftUI

nonisolated extension ECGRecording {
    /// I, II, III, aVR, aVL and aVF where available, then V1 if it is stored. The doctor's strips, in order.
    var stackedLeads: [ECGLead] {
        let available = Set(availableLeads)
        let limb: [ECGLead] = [.i, .ii, .iii, .aVR, .aVL, .aVF]
        return limb.filter(available.contains) + (storedLeads.contains(.v1) ? [.v1] : [])
    }

    /// False for a watch recording: lead I alone can't give the other limb leads.
    var hasAllLimbLeads: Bool {
        let available = Set(availableLeads)
        return [ECGLead.i, .ii, .iii, .aVR, .aVL, .aVF].allSatisfy(available.contains)
    }
}

/// One strip per lead, stacked, on a single horizontal scroll so they move together. Lead names stay at the left.
/// Each row is ±1 mV high; a taller trace overlaps its neighbours rather than being cut off.
struct LeadStack: View {
    let recording: ECGRecording

    private static let rowHeight: CGFloat = 80
    private static let pointsPerSecond: CGFloat = 100
    /// 1 mV is 10 small squares of 0.04 s, which are 4 pt wide at 100 pt/s.
    private static let pointsPerMillivolt: CGFloat = 40

    private var rows: [ECGChannel] {
        recording.stackedLeads.compactMap { recording.channel($0) }
    }

    private var seconds: Double {
        min(max(rows.map(\.waveform.duration).max() ?? 1, 1), ECGStrip.longestStrip)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                ForEach(rows, id: \.lead) { row in
                    Text(row.lead.rawValue)
                        .font(.caption.bold())
                        .frame(width: 36, height: Self.rowHeight)
                }
            }
            ScrollView(.horizontal) {
                // The grids first, then every trace over them. A trace isn't cut to its own row: a tall QRS runs into
                // the rows next to it, as on paper, and only the edges of the strips cut it.
                ZStack {
                    VStack(spacing: 0) {
                        ForEach(rows, id: \.lead) { _ in
                            ECGGrid(seconds: seconds)
                                .frame(width: seconds * Self.pointsPerSecond, height: Self.rowHeight)
                        }
                    }
                    VStack(spacing: 0) {
                        ForEach(rows, id: \.lead) { row in
                            RecordedECG(
                                waveform: Self.shown(row.waveform, seconds: seconds),
                                pointsPerMillivolt: Self.pointsPerMillivolt,
                                baselineFraction: 0.5
                            )
                            .stroke(.primary, style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
                            .frame(width: seconds * Self.pointsPerSecond, height: Self.rowHeight)
                            .accessibilityElement()
                            .accessibilityLabel("Lead \(row.lead.rawValue), \(Int(seconds)) seconds")
                        }
                    }
                }
                .clipped()
            }
        }
        .background(Color(.systemBackground))
    }

    /// The first `seconds` of the trace, so a short lead isn't stretched over the others' width.
    private static func shown(_ waveform: Waveform, seconds: Double) -> Waveform {
        let count = Int(seconds * waveform.sampleRate)
        guard count < waveform.samples.count else { return waveform }
        return Waveform(samples: Array(waveform.samples.prefix(count)), sampleRate: waveform.sampleRate)
    }
}

/// Per lead, this recording's average beat drawn over the baseline's. Only leads both recordings have.
struct BeatOverlayGrid: View {
    let recording: ECGRecording
    let baseline: ECGRecording?

    private struct Pair: Identifiable {
        var lead: ECGLead
        var current: AverageBeat
        var reference: AverageBeat
        var id: ECGLead { lead }
    }

    @State private var pairs: [Pair]?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let pairs {
                if pairs.isEmpty {
                    Text("No lead in common with the baseline has enough clean beats to compare.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 16) {
                        legend("This recording", .primary)
                        legend("Baseline", .secondary)
                    }
                    ForEach(pairs) { pair in
                        HStack(spacing: 8) {
                            Text(pair.lead.rawValue)
                                .font(.caption.bold())
                                .frame(width: 36)
                            Canvas { context, size in
                                draw(pair.reference, in: &context, size: size, style: .secondary)
                                draw(pair.current, in: &context, size: size, style: .primary)
                            }
                            .frame(height: 80)
                            .background(Color(.systemBackground), in: .rect(cornerRadius: 8))
                            .accessibilityLabel("Lead \(pair.lead.rawValue), this recording over the baseline")
                        }
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .task(id: recording.id) {
            pairs = nil
            let recording = recording, baseline = baseline
            let work = Task.detached(priority: .userInitiated) { Self.compare(recording, baseline) }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if !Task.isCancelled { pairs = result }
        }
    }

    private func legend(_ title: LocalizedStringKey, _ style: HierarchicalShapeStyle) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(style).frame(width: 16, height: 3)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Both beats start 0.1 s before R and are 0.25 s long, so time is the x axis; 1 mV is 40 pt.
    private func draw(_ beat: AverageBeat, in context: inout GraphicsContext, size: CGSize, style: HierarchicalShapeStyle) {
        guard beat.mV.count > 1 else { return }
        var path = Path()
        for (index, value) in beat.mV.enumerated() {
            let point = CGPoint(
                x: size.width * CGFloat(Double(index) / beat.sampleRate / Self.window),
                y: size.height / 2 - CGFloat(value - beat.level) * 40
            )
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        context.stroke(path, with: .style(style), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
    }

    private static let window = 0.25

    /// An average beat and the level it is drawn around.
    fileprivate struct AverageBeat: Sendable {
        var mV: [Double]
        var sampleRate: Double
        /// The median, so the trace sits mid-height.
        var level: Double
    }

    private nonisolated static func averageBeat(_ channel: ECGChannel?) -> AverageBeat? {
        guard let channel else { return nil }
        let analysis = BeatDetector.analyze(channel.waveform.samples, sampleRate: channel.waveform.sampleRate)
        guard let beat = analysis.averageBeat, beat.count > 1 else { return nil }
        return AverageBeat(mV: beat, sampleRate: channel.waveform.sampleRate, level: beat.sorted()[beat.count / 2])
    }

    private nonisolated static func compare(_ recording: ECGRecording, _ baseline: ECGRecording?) -> [Pair] {
        guard let baseline else { return [] }
        let shared = Set(baseline.availableLeads)
        return recording.stackedLeads.filter(shared.contains).compactMap { lead in
            guard let current = averageBeat(recording.channel(lead)),
                  let reference = averageBeat(baseline.channel(lead)) else { return nil }
            return Pair(lead: lead, current: current, reference: reference)
        }
    }
}
