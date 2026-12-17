import SwiftData
import UIKit

/// Paper scale for the ECG pages: 25 mm/s across and 10 mm/mV up.
nonisolated enum PDFScale {
    static let pointsPerMillimetre: CGFloat = 72 / 25.4

    /// The width of `seconds` of trace at 25 mm/s.
    static func width(seconds: Double) -> CGFloat {
        CGFloat(seconds) * 25 * pointsPerMillimetre
    }

    /// The height of `millivolts` at 10 mm/mV.
    static func height(millivolts: Double) -> CGFloat {
        CGFloat(millivolts) * 10 * pointsPerMillimetre
    }
}

/// One page of the report. `.ecg(nil)` is the baseline.
nonisolated enum ReportPage: Equatable {
    case summary
    case diary
    case ecg(UUID?)
}

/// The doctor's PDF: a summary, the diary, the baseline ECG and one ECG page per change.
/// Everything is read on the main actor first, then signals are loaded, measured and drawn in a detached task.
enum VisitReportPDF {
    /// Summary, diary, the baseline when asked, then each recording that is a change, oldest first.
    nonisolated static func pages(recordings: [RecordingEntry], includeBaseline: Bool) -> [ReportPage] {
        let shown = recordings
            .filter { $0.status.needsDoctor }
            .sorted { $0.date < $1.date }
        return [.summary, .diary] + (includeBaseline ? [.ecg(nil)] : []) + shown.map { .ecg($0.id) }
    }

    /// "Ish ECG 13 Oct – 27 Oct.pdf". One day gives "Ish ECG 27 Oct.pdf".
    nonisolated static func fileName(childName: String, from: Date, to: Date) -> String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        let name = childName.replacingOccurrences(of: "/", with: "-")
        let first = formatter.string(from: from)
        let calendar = Calendar.current
        if calendar.isDate(from, inSameDayAs: to) {
            return "\(name) ECG \(first).pdf"
        }
        return "\(name) ECG \(first) – \(formatter.string(from: to)).pdf"
    }

    /// Everything since `lastVisit`.
    static func render(store: DemoStore, since lastVisit: Date, now: Date) async -> Data {
        let start = Calendar.current.startOfDay(for: lastVisit)
        let snapshot = Snapshot(store: store, recordings: store.recordings.filter { $0.date >= start })
        let page = Task.detached(priority: .userInitiated) {
            ReportWriter(snapshot: snapshot).data(since: lastVisit, now: now, pages: pages(recordings: snapshot.recordings, includeBaseline: true))
        }
        return await page.value
    }

    /// The baseline page and this recording's page.
    /// `display` is the millivolt copy Full recording draws. The doctor's export leaves it nil and uses the saved signal.
    static func render(recording: RecordingEntry, store: DemoStore, display: ECGRecording? = nil) async -> Data {
        let snapshot = Snapshot(store: store, recordings: [recording], display: display)
        let work = Task.detached(priority: .userInitiated) {
            ReportWriter(snapshot: snapshot).data(since: nil, now: recording.date, pages: [.ecg(nil), .ecg(recording.id)])
        }
        return await work.value
    }

    /// Writes `data` as a file in the export folder, off the main actor.
    static func write(_ data: Data, named name: String) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let url = try ExportWork.freshExportFolder().appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            return url
        }.value
    }

    /// What the writer needs, copied from the store so the work can leave the main actor.
    struct Snapshot: Sendable {
        var child: ChildProfile
        var baseline: Baseline
        var planSummary: String
        var plans: PlanHistory
        var reminderTimes: [Date]
        var lastVisit: Date
        var allRecordings: [RecordingEntry]
        var recordings: [RecordingEntry]
        var diary: [DiaryEntry]
        var container: ModelContainer
        /// When set, the matching ECG page is drawn from this copy instead of the saved file.
        var displayRecording: ECGRecording?

        @MainActor init(store: DemoStore, recordings: [RecordingEntry], display: ECGRecording? = nil) {
            child = store.child
            baseline = store.baseline
            planSummary = store.plan.summary
            plans = store.plans
            reminderTimes = store.reminderTimes
            lastVisit = store.lastVisit
            allRecordings = store.recordings
            self.recordings = recordings
            diary = store.diary
            container = store.modelContainer
            displayRecording = display
        }
    }
}

/// Draws the pages with Core Graphics and UIKit text. Runs off the main actor.
nonisolated private struct ReportWriter {
    let snapshot: VisitReportPDF.Snapshot

    private static let portrait = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
    private static let landscape = CGRect(x: 0, y: 0, width: 841.8, height: 595.2)
    private static let margin: CGFloat = 36
    private static let ecgMargin: CGFloat = 28
    /// 10 s of trace is the most a page shows.
    private static let shownSeconds = 10.0

    private static let titleFont = UIFont.systemFont(ofSize: 20, weight: .bold)
    private static let headingFont = UIFont.systemFont(ofSize: 12, weight: .semibold)
    private static let bodyFont = UIFont.systemFont(ofSize: 10)
    private static let boldFont = UIFont.systemFont(ofSize: 10, weight: .semibold)
    private static let smallFont = UIFont.systemFont(ofSize: 8)

    func data(since lastVisit: Date?, now: Date, pages: [ReportPage]) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: Self.portrait)
        return renderer.pdfData { context in
            for page in pages {
                switch page {
                case .summary:
                    context.beginPage(withBounds: Self.portrait, pageInfo: [:])
                    drawSummary(in: Self.portrait, since: lastVisit ?? snapshot.lastVisit, now: now)
                case .diary:
                    context.beginPage(withBounds: Self.portrait, pageInfo: [:])
                    drawDiary(in: Self.portrait, since: lastVisit ?? snapshot.lastVisit)
                case .ecg(let id):
                    context.beginPage(withBounds: Self.landscape, pageInfo: [:])
                    autoreleasepool { drawECG(id, in: context.cgContext) }
                }
            }
        }
    }

    // MARK: Text

    private func draw(_ string: String, x: CGFloat, y: CGFloat, width: CGFloat, font: UIFont, color: UIColor = .black, alignment: NSTextAlignment = .left) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
        let box = CGSize(width: width, height: .greatestFiniteMagnitude)
        let height = ceil((string as NSString).boundingRect(with: box, options: [.usesLineFragmentOrigin], attributes: attributes, context: nil).height)
        (string as NSString).draw(with: CGRect(x: x, y: y, width: width, height: height), options: [.usesLineFragmentOrigin], attributes: attributes, context: nil)
        return height
    }

    private func height(_ string: String, width: CGFloat, font: UIFont) -> CGFloat {
        let box = CGSize(width: width, height: .greatestFiniteMagnitude)
        return ceil((string as NSString).boundingRect(with: box, options: [.usesLineFragmentOrigin], attributes: [.font: font], context: nil).height)
    }

    private func date(_ date: Date, time: Bool = false) -> String {
        date.formatted(time ? .dateTime.day().month(.abbreviated).year().hour().minute() : .dateTime.day().month(.abbreviated).year())
    }

    /// "Extra recording" when the recording went beyond the plan that day, otherwise "Scheduled check".
    private func kindTitle(_ entry: RecordingEntry) -> String {
        let isExtra = PlanChecks.isExtra(
            entry, plans: snapshot.plans, reminderTimes: snapshot.reminderTimes, recordings: snapshot.allRecordings
        )
        return isExtra ? String(localized: "Extra recording") : String(localized: "Scheduled check")
    }

    private func rule(at y: CGFloat, in page: CGRect) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: Self.margin, y: y))
        path.addLine(to: CGPoint(x: page.width - Self.margin, y: y))
        UIColor(white: 0.8, alpha: 1).setStroke()
        path.lineWidth = 0.5
        path.stroke()
    }

    // MARK: Summary

    private func drawSummary(in page: CGRect, since lastVisit: Date, now: Date) {
        let x = Self.margin
        let width = page.width - 2 * x
        var y = Self.margin
        let child = snapshot.child
        y += draw(String(localized: "\(child.name) ECG report"), x: x, y: y, width: width, font: Self.titleFont) + 4
        y += draw(String(localized: "Since last visit, \(date(lastVisit)) to \(date(now))"), x: x, y: y, width: width, font: Self.bodyFont, color: .darkGray) + 12

        y += draw(String(localized: "\(child.age) years · \(child.condition.title)"), x: x, y: y, width: width, font: Self.bodyFont) + 10

        y += draw(String(localized: "Baseline"), x: x, y: y, width: width, font: Self.headingFont) + 2
        let baseline = snapshot.baseline
        let device = baseline.recording?.deviceModel ?? baseline.device.title
        y += draw("\(date(baseline.recordedAt)) · \(baseline.heartRate) bpm · \(device)", x: x, y: y, width: width, font: Self.bodyFont) + 10

        y += draw(String(localized: "Recording plan"), x: x, y: y, width: width, font: Self.headingFont) + 2
        y += draw(snapshot.planSummary, x: x, y: y, width: width, font: Self.bodyFont) + 10

        let summary = VisitSummary.make(
            since: lastVisit, through: now, plans: snapshot.plans, reminderTimes: snapshot.reminderTimes,
            recordings: snapshot.allRecordings, diary: snapshot.diary
        )
        y += draw(String(localized: "Since last visit"), x: x, y: y, width: width, font: Self.headingFont) + 2
        y += draw(
            String(localized: "\(summary.checksDone) of \(summary.checksExpected) checks · \(summary.changes) changes · \(summary.signs) signs"),
            x: x, y: y, width: width, font: Self.bodyFont
        ) + 4
        let counts = VisitSummary.signCounts(since: lastVisit, recordings: snapshot.allRecordings, diary: snapshot.diary)
        for count in counts {
            var line = "\(count.sign.title) · \(count.times)"
            if let activity = count.topActivity { line += " · \(activity.title)" }
            y += draw(line, x: x + 8, y: y, width: width - 8, font: Self.bodyFont) + 2
        }
        y += 10

        y += draw(String(localized: "Recordings"), x: x, y: y, width: width, font: Self.headingFont) + 4
        let columns: [(CGFloat, CGFloat)] = [(0, 150), (150, 150), (300, 100), (400, width - 400)]
        let headers = [String(localized: "Date"), String(localized: "Context"), String(localized: "Status"), String(localized: "Heart rate")]
        for (header, column) in zip(headers, columns) {
            _ = draw(header, x: x + column.0, y: y, width: column.1, font: Self.boldFont)
        }
        y += 14
        rule(at: y - 2, in: page)
        let rows = snapshot.recordings.sorted { $0.date < $1.date }
        let rowHeight: CGFloat = 15
        let room = Int((page.height - Self.margin - y) / rowHeight)
        let fits = rows.count <= room ? rows.count : max(room - 1, 0)
        for entry in rows.prefix(fits) {
            let cells = [date(entry.date, time: true), kindTitle(entry), entry.status.doctorTitle, "\(entry.heartRate) bpm"]
            for (cell, column) in zip(cells, columns) {
                _ = draw(cell, x: x + column.0, y: y, width: column.1, font: Self.bodyFont)
            }
            y += rowHeight
        }
        if rows.isEmpty {
            _ = draw(String(localized: "No recordings"), x: x, y: y, width: width, font: Self.bodyFont, color: .darkGray)
        } else if fits < rows.count {
            _ = draw(String(localized: "And \(rows.count - fits) more recordings, in the CSV export."), x: x, y: y, width: width, font: Self.bodyFont, color: .darkGray)
        }
    }

    // MARK: Diary

    private func drawDiary(in page: CGRect, since lastVisit: Date) {
        let x = Self.margin
        let width = page.width - 2 * x
        var y = Self.margin
        let calendar = Calendar.current
        y += draw(String(localized: "Diary"), x: x, y: y, width: width, font: Self.titleFont) + 8

        let start = calendar.startOfDay(for: lastVisit)
        let entries = snapshot.diary.filter { $0.startedAt >= start }.sorted { $0.startedAt < $1.startedAt }
        if entries.isEmpty {
            _ = draw(String(localized: "No diary entries since the last visit."), x: x, y: y, width: width, font: Self.bodyFont, color: .darkGray)
            return
        }
        var shown = 0
        for entry in entries {
            var lines: [(String, UIFont)] = []
            var title = date(entry.startedAt, time: true)
            if let activity = entry.activity { title += " · \(activity.title)" }
            lines.append((title, Self.boldFont))
            if !entry.orderedSigns.isEmpty {
                lines.append((entry.orderedSigns.map(\.title).joined(separator: ", "), Self.bodyFont))
            }
            if !entry.medicine.isEmpty {
                lines.append((String(localized: "Medicine: \(entry.medicine)"), Self.bodyFont))
            }
            if !entry.text.isEmpty { lines.append((entry.text, Self.bodyFont)) }
            let total = lines.reduce(CGFloat(0)) { $0 + height($1.0, width: width, font: $1.1) + 1 } + 8
            // Keep a line for "and N more".
            guard y + total <= page.height - Self.margin - 14 else { break }
            for (line, font) in lines {
                y += draw(line, x: x, y: y, width: width, font: font, color: font == Self.smallFont ? .darkGray : .black) + 1
            }
            y += 8
            shown += 1
        }
        if shown < entries.count {
            _ = draw(String(localized: "And \(entries.count - shown) more diary entries, in the app."), x: x, y: y, width: width, font: Self.bodyFont, color: .darkGray)
        }
    }

    // MARK: ECG

    private func drawECG(_ id: UUID?, in context: CGContext) {
        let page = Self.landscape
        let margin = Self.ecgMargin
        let width = page.width - 2 * margin
        var y = margin
        let entry = id.flatMap { id in snapshot.recordings.first { $0.id == id } ?? snapshot.allRecordings.first { $0.id == id } }
        let recording: ECGRecording?
        let matchesDisplay = id != nil && snapshot.displayRecording?.id == id
        if matchesDisplay {
            recording = snapshot.displayRecording
        } else if let id {
            recording = (try? ECGDatabase.recording(for: id, in: snapshot.container)) ?? nil
        } else {
            recording = snapshot.baseline.recording
        }

        let title: String
        let subtitle: String
        if let entry {
            title = String(localized: "\(snapshot.child.name) · \(date(entry.date, time: true))")
            subtitle = "\(kindTitle(entry)) · \(entry.status.doctorTitle) · \(entry.heartRate) bpm · \(recording?.deviceModel ?? entry.device.title)"
        } else {
            title = String(localized: "\(snapshot.child.name) · Baseline ECG · \(date(snapshot.baseline.recordedAt))")
            subtitle = "\(snapshot.baseline.heartRate) bpm · \(snapshot.baseline.recording?.deviceModel ?? snapshot.baseline.device.title)"
        }
        y += draw(title, x: margin, y: y, width: width, font: .systemFont(ofSize: 14, weight: .bold)) + 2
        y += draw(subtitle, x: margin, y: y, width: width, font: Self.bodyFont) + 2

        guard let recording else {
            _ = draw(String(localized: "This recording has no signal."), x: margin, y: y + 8, width: width, font: Self.bodyFont, color: .darkGray)
            return
        }
        let intervals = BeatIntervals.measure(recording)
        // A number that couldn't be measured is "—" with no unit after it.
        let numbers = [
            intervals?.heartRate.map { String(localized: "Heart rate \($0) bpm") } ?? String(localized: "Heart rate —"),
            intervals?.rr.map { String(localized: "RR \($0) ms") } ?? String(localized: "RR —"),
            intervals?.pr.map { String(localized: "PR \($0) ms") } ?? String(localized: "PR —"),
            intervals?.qrs.map { String(localized: "QRS \($0) ms") } ?? String(localized: "QRS —"),
        ].joined(separator: " · ")
        y += draw(numbers, x: margin, y: y, width: width, font: Self.boldFont) + 8

        // Full recording passes its display copy, so the page shows the same stored leads as the strip.
        // The doctor's report still stacks derived limb leads beside the stored ones.
        let leads = matchesDisplay ? recording.channels : recording.stackedLeads.compactMap { recording.channel($0) }
        guard !leads.isEmpty else {
            _ = draw(String(localized: "This recording has no signal."), x: margin, y: y, width: width, font: Self.bodyFont, color: .darkGray)
            return
        }

        // Grid rows are whole large squares (5 mm) high, as many as fit.
        let square = 5 * PDFScale.pointsPerMillimetre
        let footer: CGFloat = 14
        let gap: CGFloat = 4
        let available = page.height - margin - footer - y
        let perRow = (available - gap * CGFloat(leads.count - 1)) / CGFloat(leads.count)
        let squares = min(6, max(Int(perRow / square), 2))
        let rowHeight = CGFloat(squares) * square
        let labelWidth: CGFloat = 26
        let leadIn = 2 * square
        let gridX = margin + labelWidth
        let gridWidth = leadIn + PDFScale.width(seconds: Self.shownSeconds)

        let rows = leads.indices.map { index in
            CGRect(x: gridX, y: y + CGFloat(index) * (rowHeight + gap), width: gridWidth, height: rowHeight)
        }
        for (channel, row) in zip(leads, rows) {
            _ = draw(channel.lead.rawValue, x: margin, y: row.midY - 6, width: labelWidth - 4, font: Self.boldFont)
            drawGrid(row, in: context)
        }
        // Over all the grids, so a tall QRS runs into the rows next to it, as on paper, and stays inside the strips.
        let strips = rows.reduce(rows[0]) { $0.union($1) }
        for (channel, row) in zip(leads, rows) {
            drawTrace(channel.waveform, in: row, within: strips, leadIn: leadIn, context: context)
        }
        _ = draw(
            String(localized: "25 mm/s · 10 mm/mV · 1 mV calibration pulse at the start of each lead"),
            x: margin, y: page.height - margin - 10, width: width, font: Self.smallFont, color: .darkGray
        )
    }

    private func drawGrid(_ rect: CGRect, in context: CGContext) {
        context.saveGState()
        context.clip(to: rect)
        let millimetre = PDFScale.pointsPerMillimetre
        let steps: [(CGFloat, UIColor, CGFloat)] = [
            (1, UIColor(red: 1, green: 0.82, blue: 0.82, alpha: 1), 0.25),
            (5, UIColor(red: 0.96, green: 0.6, blue: 0.6, alpha: 1), 0.6),
        ]
        for (every, color, lineWidth) in steps {
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(lineWidth)
            var x = rect.minX
            while x <= rect.maxX + 0.01 {
                context.move(to: CGPoint(x: x, y: rect.minY))
                context.addLine(to: CGPoint(x: x, y: rect.maxY))
                x += every * millimetre
            }
            var y = rect.minY
            while y <= rect.maxY + 0.01 {
                context.move(to: CGPoint(x: rect.minX, y: y))
                context.addLine(to: CGPoint(x: rect.maxX, y: y))
                y += every * millimetre
            }
            context.strokePath()
        }
        context.restoreGState()
    }

    /// The calibration pulse in the lead-in, then the first 10 s of the lead, around the row's mid-line.
    /// Clipped to `area`, not to the row, so a trace taller than its row isn't cut off.
    private func drawTrace(_ waveform: Waveform, in rect: CGRect, within area: CGRect, leadIn: CGFloat, context: CGContext) {
        context.saveGState()
        context.clip(to: area)
        context.setStrokeColor(UIColor.black.cgColor)
        context.setLineWidth(0.8)
        context.setLineJoin(.round)
        let base = rect.midY
        let pulseStart = rect.minX + 0.5 * leadIn / 2
        let pulseWidth = 5 * PDFScale.pointsPerMillimetre
        let pulseHeight = PDFScale.height(millivolts: 1)
        context.move(to: CGPoint(x: rect.minX, y: base))
        context.addLine(to: CGPoint(x: pulseStart, y: base))
        context.addLine(to: CGPoint(x: pulseStart, y: base - pulseHeight))
        context.addLine(to: CGPoint(x: pulseStart + pulseWidth, y: base - pulseHeight))
        context.addLine(to: CGPoint(x: pulseStart + pulseWidth, y: base))
        context.addLine(to: CGPoint(x: rect.minX + leadIn, y: base))
        context.strokePath()

        let rate = waveform.sampleRate
        let count = min(waveform.samples.count, Int(Self.shownSeconds * rate))
        if count > 1, rate > 0 {
            let samples = waveform.samples
            let median = Double(waveform.samples.sorted()[samples.count / 2])
            let x0 = rect.minX + leadIn
            for index in 0..<count {
                let point = CGPoint(
                    x: x0 + PDFScale.width(seconds: Double(index) / rate),
                    y: base - PDFScale.height(millivolts: Double(samples[index]) - median)
                )
                index == 0 ? context.move(to: point) : context.addLine(to: point)
            }
            context.strokePath()
        }
        context.restoreGState()
    }
}
