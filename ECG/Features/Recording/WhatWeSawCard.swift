import Charts
import SwiftUI

/// What the result screen knows about the recording's signal.
enum ResultFindings {
    case loading
    /// No stored signal, for example an entry saved without one.
    case missing
    case ready(RecordingFindings)
}

/// "What we saw": the summary sentence, the heart rate over the whole recording against the child's
/// usual range, and a heartbeat close-up with the child's usual beat overlaid.
struct WhatWeSawCard: View {
    let findings: ResultFindings
    let childName: String
    let status: RecordingStatus
    /// The charts (heart rate and the ECG close-up) always fold behind a "Show details" row:
    /// folded to start with when there's no change, open when something differs.
    var collapsesTrace = false
    @State private var toggled = false

    private var showsTrace: Bool { collapsesTrace ? toggled : !toggled }
    private var traceIsShown: Bool { showsTrace }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What we saw")
                .font(.title3.weight(.semibold))
            switch findings {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            case .missing:
                summary(CareContent.findingsCompared(childName: childName).text)
            case .ready(let findings):
                summary(findings.summary(childName: childName, status: status))
                if !findings.heartRateSeries.isEmpty || findings.closeUp != nil {
                    showECGRow
                }
                if traceIsShown {
                    if !findings.heartRateSeries.isEmpty {
                        HeartRateSection(findings: findings)
                            .padding(.top, 6)
                            .transition(.opacity)
                    }
                    if let closeUp = findings.closeUp {
                        CloseUpSection(closeUp: closeUp, usualBeat: usualBeat(of: findings), childName: childName)
                            .padding(.top, 6)
                            .transition(.opacity)
                    }
                    FindingsLegend(
                        showsUsualBeat: findings.closeUp != nil && usualBeat(of: findings) != nil,
                        showsUsualRange: !findings.heartRateSeries.isEmpty && findings.usualRange != nil,
                        childName: childName
                    )
                }
            }
        }
        .resultCard()
    }

    private var showECGRow: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { toggled.toggle() }
        } label: {
            HStack {
                Text(showsTrace ? "Hide details" : "Show details")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .rotationEffect(.degrees(showsTrace ? 180 : 0))
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
        .accessibilityIdentifier("result.showECG")
        .accessibilityValue(showsTrace ? Text("Shown") : Text("Hidden"))
    }

    private func summary(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.boldingTimes(in: text))
                .fixedSize(horizontal: false, vertical: true)
            if !CareContent.findingsWordingApproved {
                DraftBadge()
            }
        }
    }

    private func usualBeat(of findings: RecordingFindings) -> UsualBeat? {
        guard let samples = findings.usualBeat, let sampleRate = findings.usualBeatSampleRate, sampleRate > 0 else { return nil }
        return UsualBeat(samples: samples, sampleRate: sampleRate)
    }

    /// The summary with every m:ss time in bold.
    static func boldingTimes(in text: String) -> AttributedString {
        var attributed = AttributedString(text)
        for match in text.matches(of: #/\d+:\d{2}/#) {
            if let range = Range(match.range, in: attributed) {
                attributed[range].inlinePresentationIntent = .stronglyEmphasized
            }
        }
        return attributed
    }
}

// MARK: - Colours

/// The result's chart colours. Amber stretches and the green band are always labelled, never colour alone.
enum FindingsPalette {
    static let usualRangeFill = Color.green.opacity(0.18)
    static let usualRangeText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.45, green: 0.85, blue: 0.55, alpha: 1)
            : UIColor(red: 0.14, green: 0.54, blue: 0.24, alpha: 1)
    })
    static let changeFill = Color.orange.opacity(0.2)
    static let changeText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.75, blue: 0.35, alpha: 1)
            : UIColor(red: 0.54, green: 0.35, blue: 0, alpha: 1)
    })
    static let usualBeat = Color(.systemGray3)
    static let paper = Color.red.opacity(0.035)
    static let gridMinor = Color.red.opacity(0.14)
    static let gridMajor = Color.red.opacity(0.32)
}

// MARK: - Heart rate

private struct HeartRateSection: View {
    let findings: RecordingFindings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Heart rate · whole recording")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text("beats per minute")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            chart
                .frame(height: 190)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("result.heartRateChart")
    }

    private var duration: Double { max(findings.duration, 1) }

    private var chart: some View {
        let domain = yDomain
        return Chart {
            ForEach(Array(findings.segments.enumerated()), id: \.offset) { _, segment in
                RectangleMark(
                    xStart: .value("Start", segment.start),
                    xEnd: .value("End", segment.end),
                    yStart: .value("Low", domain.lowerBound),
                    yEnd: .value("High", domain.upperBound)
                )
                .foregroundStyle(FindingsPalette.changeFill)
                .annotation(position: .overlay, alignment: .top, spacing: 4) {
                    Text("\(RecordingFindings.clock(segment.start))–\(RecordingFindings.clock(segment.end))")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(FindingsPalette.changeText)
                        .padding(.top, 4)
                }
            }
            if let range = findings.usualRange {
                RectangleMark(
                    xStart: .value("Start", 0.0),
                    xEnd: .value("End", duration),
                    yStart: .value("Low", range.lowerBound),
                    yEnd: .value("High", range.upperBound)
                )
                .foregroundStyle(FindingsPalette.usualRangeFill)
                .annotation(position: .overlay, alignment: .bottomLeading, spacing: 4) {
                    Text("Usual range")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(FindingsPalette.usualRangeText)
                        .padding(.leading, 6)
                        .padding(.bottom, 3)
                }
            }
            ForEach(Array(findings.heartRateSeries.enumerated()), id: \.offset) { _, point in
                LineMark(x: .value("Time", point.time), y: .value("Heart rate", point.bpm))
                    .foregroundStyle(Color.primary)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
        }
        .chartXScale(domain: 0...duration)
        .chartYScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: xTicks) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel(anchor: anchor(for: value.as(Double.self))) {
                    if let seconds = value.as(Double.self) {
                        Text(RecordingFindings.clock(seconds))
                            .monospacedDigit()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4))
        }
    }

    /// The first and last labels sit inside the plot, so 0:00 and the end are never cut off.
    private func anchor(for seconds: Double?) -> UnitPoint? {
        guard let seconds else { return nil }
        if seconds <= 0 { return .topLeading }
        if seconds >= duration - 0.01 { return .topTrailing }
        return nil
    }

    /// 0:00, a round step, and the end.
    private var xTicks: [Double] {
        let step = [5.0, 10, 15, 20, 30, 60, 120, 300, 600].first { duration / $0 <= 5 } ?? 600
        var ticks = Array(stride(from: 0, to: duration - step * 0.4, by: step))
        ticks.append(duration)
        return ticks
    }

    /// The series and the band, with room above for the stretch labels.
    private var yDomain: ClosedRange<Double> {
        var values = findings.heartRateSeries.map(\.bpm)
        if let range = findings.usualRange {
            values += [range.lowerBound, range.upperBound]
        }
        let low = values.min() ?? 60
        let high = values.max() ?? 120
        let pad = max(5, (high - low) * 0.12)
        let headroom = findings.segments.isEmpty ? pad : pad * 2.2
        return max(0, low - pad)...(high + headroom)
    }

    private var accessibilityText: Text {
        var parts: [String] = [String(localized: "Heart rate over the whole recording.")]
        if let range = findings.usualRange {
            parts.append(String(localized: "Usual range \(Int(range.lowerBound.rounded())) to \(Int(range.upperBound.rounded())) beats per minute."))
        }
        for segment in findings.segments {
            let start = RecordingFindings.clock(segment.start)
            let end = RecordingFindings.clock(segment.end)
            switch segment.direction {
            case .faster: parts.append(String(localized: "Faster than usual from \(start) to \(end)."))
            case .slower: parts.append(String(localized: "Slower than usual from \(start) to \(end)."))
            }
        }
        return Text(parts.joined(separator: " "))
    }
}

// MARK: - Close-up

struct UsualBeat {
    /// In mV, from 0.1 s before the R peak to 0.15 s after it.
    var samples: [Double]
    var sampleRate: Double

    /// Where the R peak sits in the beat, in seconds.
    static let peakOffset = 0.1
}

private struct CloseUpSection: View {
    let closeUp: RecordingFindings.CloseUp
    let usualBeat: UsualBeat?
    let childName: String

    private var seconds: Double { Double(closeUp.samples.count) / closeUp.sampleRate }
    private var range: String {
        "\(RecordingFindings.clock(closeUp.start))–\(RecordingFindings.clock(closeUp.start + seconds))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Heartbeat close-up · \(range)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            CloseUpTrace(closeUp: closeUp, usualBeat: usualBeat)
                .frame(height: 150)
                .clipShape(.rect(cornerRadius: 10))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(usualBeat == nil
            ? Text("Heartbeat close-up from \(range).")
            : Text("Heartbeat close-up from \(range), with \(childName)'s usual beat drawn over each heartbeat."))
        .accessibilityIdentifier("result.closeUp")
    }
}

/// Today's trace on ECG paper, with the usual beat in light grey under each detected beat.
/// The grid is light every 0.2 s and 0.5 mV, darker every second. The height fits the trace.
private struct CloseUpTrace: View {
    let closeUp: RecordingFindings.CloseUp
    let usualBeat: UsualBeat?

    var body: some View {
        let overlays = usualBeatOverlays
        let range = voltageRange(overlays: overlays)
        Canvas { context, size in
            let seconds = Double(closeUp.samples.count) / closeUp.sampleRate
            guard seconds > 0, size.width > 0, size.height > 0 else { return }
            let pointsPerSecond = size.width / seconds
            let pointsPerMillivolt = size.height / (range.upperBound - range.lowerBound)
            func x(_ time: Double) -> CGFloat { time * pointsPerSecond }
            func y(_ millivolts: Double) -> CGFloat { (range.upperBound - millivolts) * pointsPerMillivolt }

            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(FindingsPalette.paper))

            // Grid: light every 0.2 s and 0.5 mV, darker every second.
            var minor = Path()
            var major = Path()
            for step in 0...Int((seconds / 0.2).rounded(.down)) {
                let lineX = x(Double(step) * 0.2)
                var line = Path()
                line.move(to: CGPoint(x: lineX, y: 0))
                line.addLine(to: CGPoint(x: lineX, y: size.height))
                if step % 5 == 0 { major.addPath(line) } else { minor.addPath(line) }
            }
            var level = (range.lowerBound / 0.5).rounded(.up) * 0.5
            while level <= range.upperBound {
                minor.move(to: CGPoint(x: 0, y: y(level)))
                minor.addLine(to: CGPoint(x: size.width, y: y(level)))
                level += 0.5
            }
            context.stroke(minor, with: .color(FindingsPalette.gridMinor), lineWidth: 0.6)
            context.stroke(major, with: .color(FindingsPalette.gridMajor), lineWidth: 1)

            // The usual beat at each R peak, under today's trace.
            if let usualBeat {
                var usual = Path()
                for overlay in overlays {
                    for (index, value) in usualBeat.samples.enumerated() {
                        let point = CGPoint(x: x(overlay.start + Double(index) / usualBeat.sampleRate), y: y(value + overlay.offset))
                        if index == 0 { usual.move(to: point) } else { usual.addLine(to: point) }
                    }
                }
                context.stroke(usual, with: .color(FindingsPalette.usualBeat), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }

            var today = Path()
            for (index, sample) in closeUp.samples.enumerated() {
                let point = CGPoint(x: x(Double(index) / closeUp.sampleRate), y: y(Double(sample)))
                if index == 0 { today.move(to: point) } else { today.addLine(to: point) }
            }
            context.stroke(today, with: .color(.primary), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
        }
    }

    /// Where each usual beat starts (seconds from the window's start) and how far it is shifted, in mV,
    /// so it sits on today's trace: its mean matches the mean of today's samples it covers.
    private var usualBeatOverlays: [(start: Double, offset: Double)] {
        guard let usualBeat, !usualBeat.samples.isEmpty else { return [] }
        let samples = closeUp.samples
        return closeUp.rPeakTimes.map { peak in
            let start = peak - UsualBeat.peakOffset
            var todaySum = 0.0
            var usualSum = 0.0
            var count = 0
            for (index, value) in usualBeat.samples.enumerated() {
                let todayIndex = Int(((start + Double(index) / usualBeat.sampleRate) * closeUp.sampleRate).rounded())
                guard samples.indices.contains(todayIndex) else { continue }
                todaySum += Double(samples[todayIndex])
                usualSum += value
                count += 1
            }
            let offset = count > 0 ? (todaySum - usualSum) / Double(count) : 0
            return (start: start, offset: offset)
        }
    }

    /// Today's samples and the overlaid beats, with a little room above and below.
    private func voltageRange(overlays: [(start: Double, offset: Double)]) -> ClosedRange<Double> {
        var low = Double(closeUp.samples.min() ?? 0)
        var high = Double(closeUp.samples.max() ?? 1)
        if let usualBeat, let beatLow = usualBeat.samples.min(), let beatHigh = usualBeat.samples.max() {
            for overlay in overlays {
                low = min(low, beatLow + overlay.offset)
                high = max(high, beatHigh + overlay.offset)
            }
        }
        if high - low < 0.5 {
            let middle = (high + low) / 2
            low = middle - 0.25
            high = middle + 0.25
        }
        let pad = (high - low) * 0.12
        return (low - pad)...(high + pad)
    }
}

// MARK: - Legend

private struct FindingsLegend: View {
    let showsUsualBeat: Bool
    let showsUsualRange: Bool
    let childName: String

    var body: some View {
        FlowLayout(spacing: 14) {
            item("Today") {
                Capsule().fill(Color.primary).frame(width: 18, height: 2)
            }
            if showsUsualBeat {
                item("\(childName)'s usual beat") {
                    Capsule().fill(FindingsPalette.usualBeat).frame(width: 18, height: 4)
                }
            }
            if showsUsualRange {
                item("Usual range") {
                    RoundedRectangle(cornerRadius: 3).fill(FindingsPalette.usualRangeFill).frame(width: 18, height: 12)
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
    }

    private func item(_ title: LocalizedStringKey, @ViewBuilder swatch: () -> some View) -> some View {
        HStack(spacing: 6) {
            swatch()
            Text(title)
        }
    }
}

// MARK: - Card

extension View {
    /// A white result card, as in the picked mockups.
    func resultCard() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.baymoCard, in: .rect(cornerRadius: 24))
    }
}
