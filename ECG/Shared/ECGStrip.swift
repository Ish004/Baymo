import SwiftUI

/// A synthetic ECG trace drawn from a formula. Demo only.
nonisolated struct SyntheticECG: Shape {
    var heartRate: Double
    var seconds: Double
    var irregular = false
    var amplitude = 1.0

    func path(in rect: CGRect) -> Path {
        let beats = SyntheticECGSignal.beatTimes(heartRate: heartRate, until: seconds + 1, irregular: irregular)
        let steps = max(Int(seconds * 250), 2)
        var path = Path()
        for step in 0...steps {
            let t = Double(step) / Double(steps) * seconds
            let x = rect.minX + rect.width * CGFloat(step) / CGFloat(steps)
            let voltage = SyntheticECGSignal.voltage(at: t, beats: beats) * amplitude
            let y = rect.minY + rect.height * CGFloat(0.65 - 0.55 * voltage)
            if step == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}

/// Clinical paper on the phone: 25 mm/s across and 10 mm/mV up.
/// Millimetres follow the display, so a 4-second row is about 100 mm on the glass.
nonisolated enum ScreenPaper {
    static let millimetresPerSecond: CGFloat = 25
    static let millimetresPerMillivolt: CGFloat = 10
    /// The row shows ±2 mV. A normal QRS stays inside it.
    static let rowMillivolts: CGFloat = 4

    /// About 326 ppi at 2x and about 460 ppi at 3x. `pixelsPerPoint` is the view's display scale.
    nonisolated static func pointsPerMillimetre(pixelsPerPoint: CGFloat) -> CGFloat {
        let pixelsPerInch: CGFloat = pixelsPerPoint >= 2.5 ? 460 : 326
        return (pixelsPerInch / max(pixelsPerPoint, 1)) / 25.4
    }

    nonisolated static func pointsPerMillivolt(pixelsPerPoint: CGFloat) -> CGFloat {
        millimetresPerMillivolt * pointsPerMillimetre(pixelsPerPoint: pixelsPerPoint)
    }

    nonisolated static func width(seconds: Double, pixelsPerPoint: CGFloat) -> CGFloat {
        CGFloat(max(seconds, 0.04)) * millimetresPerSecond * pointsPerMillimetre(pixelsPerPoint: pixelsPerPoint)
    }

    nonisolated static func rowHeight(pixelsPerPoint: CGFloat) -> CGFloat {
        rowMillivolts * pointsPerMillivolt(pixelsPerPoint: pixelsPerPoint)
    }
}

/// One stored lead, ready to draw. `level` is the median, taken once so the paper stays still while scrolling.
nonisolated struct PaperLead: Equatable, Sendable, Identifiable {
    var name: String
    var samples: [Float]
    var sampleRate: Double
    var level: Double

    var id: String { name }
    var duration: Double { sampleRate > 0 ? Double(samples.count) / sampleRate : 0 }
}

/// A stretch of the recording marked “Different here”, in seconds of the trace.
nonisolated struct PaperHighlight: Equatable, Sendable {
    var start: Double
    var end: Double
}

/// Column envelope for the paper strip. One column is the min and max of the samples that land in it,
/// so a long check stays a line instead of a solid bar, and a QRS peak is not lost between pixels.
nonisolated enum PaperTrace {
    /// Flat, then 1 mV, then flat. The recording's 0:00 starts after this.
    static let leadInSeconds = 0.6
    static let pulseStart = 0.2
    static let pulseEnd = 0.4
    static let minimumZoom: CGFloat = 1
    static let maximumZoom: CGFloat = 8

    struct Column: Equatable, Sendable {
        var low: Double
        var high: Double
    }

    static func level(of samples: [Float]) -> Double {
        guard !samples.isEmpty else { return 0 }
        return Double(samples.sorted()[samples.count / 2])
    }

    /// Min and max of (sample − level) from `start` to `end` seconds, in `count` columns.
    /// An empty column keeps the previous value, so the line does not break between samples.
    static func columns(samples: [Float], sampleRate: Double, level: Double, from start: Double, to end: Double, count: Int) -> [Column] {
        guard sampleRate > 0, samples.count > 1, count > 0, end > start else { return [] }
        let span = end - start
        var columns = [Column](repeating: Column(low: .infinity, high: -.infinity), count: count)
        let first = max(0, Int((start * sampleRate).rounded(.down)))
        let last = min(samples.count - 1, Int((end * sampleRate).rounded(.up)))
        guard first <= last else { return [] }
        for index in first...last {
            let time = Double(index) / sampleRate
            let slot = min(count - 1, max(0, Int(((time - start) / span) * Double(count))))
            let value = Double(samples[index]) - level
            if value < columns[slot].low { columns[slot].low = value }
            if value > columns[slot].high { columns[slot].high = value }
        }
        var carried: Column?
        for index in columns.indices {
            if columns[index].low.isFinite {
                carried = columns[index]
            } else if let carried {
                columns[index] = carried
            }
        }
        return columns
    }
}

/// A recorded trace, e.g. from Apple Watch. 1 mV spans a quarter of the height unless `pointsPerMillivolt` says otherwise.
nonisolated struct RecordedECG: Shape {
    var waveform: Waveform
    /// Paper scale: 10 small squares of 4 pt at 100 pt/s is 40 pt.
    var pointsPerMillivolt: CGFloat?
    /// Where the median sits, as a share of the height from the top.
    var baselineFraction: CGFloat = 0.6
    /// Keep `pointsPerMillivolt` even when the trace is far larger than the row. A tall spike is clipped by the row.
    var locksGain = false

    func path(in rect: CGRect) -> Path {
        let samples = waveform.samples
        guard samples.count > 1 else { return Path() }
        let median = Double(samples.sorted()[samples.count / 2])
        let swing = samples.reduce(0.0) { partial, sample in
            max(partial, abs(Double(sample) - median))
        }
        // Paper scale is for millivolts. ADC counts from the belt are far outside that range, so fit those traces to the row.
        let pointsPerMillivolt: CGFloat
        if !locksGain, swing > 20 {
            let room = rect.height * min(baselineFraction, 1 - baselineFraction) * 0.9
            pointsPerMillivolt = room / CGFloat(max(swing, 1))
        } else {
            pointsPerMillivolt = self.pointsPerMillivolt ?? rect.height / 4
        }
        var path = Path()
        for (index, sample) in samples.enumerated() {
            let x = rect.minX + rect.width * CGFloat(index) / CGFloat(samples.count - 1)
            let y = rect.minY + rect.height * baselineFraction - CGFloat(Double(sample) - median) * pointsPerMillivolt
            if index == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}

/// ECG paper grid: small squares are 0.04 s, large squares 0.2 s.
struct ECGGrid: View {
    var seconds: Double
    var color: Color = .red

    var body: some View {
        Canvas { context, size in
            let small = size.width / (seconds * 25)
            var index = 0
            var x = 0.0
            while x <= size.width {
                var line = Path()
                line.move(to: CGPoint(x: x, y: 0))
                line.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(line, with: .color(color.opacity(index % 5 == 0 ? 0.3 : 0.12)), lineWidth: index % 5 == 0 ? 0.8 : 0.5)
                x += small
                index += 1
            }
            index = 0
            var y = 0.0
            while y <= size.height {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(line, with: .color(color.opacity(index % 5 == 0 ? 0.3 : 0.12)), lineWidth: index % 5 == 0 ? 0.8 : 0.5)
                y += small
                index += 1
            }
        }
    }
}

/// Doctor-only waveform strip. Parents never see a waveform.
struct ECGStrip: View {
    private enum Source {
        case synthetic(heartRate: Int, irregular: Bool, amplitude: Double)
        case recorded(Waveform)
    }

    private let source: Source
    private let seconds: Double

    init(heartRate: Int, irregular: Bool = false, amplitude: Double = 1, seconds: Double = 10) {
        source = .synthetic(heartRate: heartRate, irregular: irregular, amplitude: amplitude)
        self.seconds = seconds
    }

    /// Longest stretch drawn: at 100 pt/s a 5-minute recording would be a 30,000 pt wide path.
    static let longestStrip: Double = 60

    init(waveform: Waveform) {
        let count = min(waveform.samples.count, Int(Self.longestStrip * waveform.sampleRate))
        let shown = count < waveform.samples.count
            ? Waveform(samples: Array(waveform.samples.prefix(count)), sampleRate: waveform.sampleRate)
            : waveform
        source = .recorded(shown)
        seconds = max(shown.duration, 1)
    }

    var body: some View {
        ScrollView(.horizontal) {
            ZStack {
                ECGGrid(seconds: seconds)
                trace
                    .stroke(.primary, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
            }
            .frame(width: seconds * 100, height: 160)
        }
        .background(Color(.systemBackground))
        .clipShape(.rect(cornerRadius: 12))
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
    }

    private var trace: AnyShape {
        switch source {
        case let .synthetic(heartRate, irregular, amplitude):
            AnyShape(SyntheticECG(heartRate: Double(heartRate), seconds: seconds, irregular: irregular, amplitude: amplitude))
        case let .recorded(waveform):
            AnyShape(RecordedECG(waveform: waveform))
        }
    }

    private var accessibilityLabel: Text {
        switch source {
        case .synthetic: Text("ECG waveform, \(Int(seconds)) seconds")
        case .recorded: Text("ECG waveform, \(Int(seconds)) seconds, recorded")
        }
    }
}

#Preview {
    VStack {
        ECGStrip(heartRate: 104)
        ECGStrip(waveform: Waveform(samples: SyntheticECGSignal.samples(heartRate: 100, seconds: 30, sampleRate: 512, noise: 0.02), sampleRate: 512))
    }
    .padding()
}
