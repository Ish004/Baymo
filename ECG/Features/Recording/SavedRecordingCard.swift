import SwiftUI

/// Every recording entry point uses the same staged symptom form and saved outcomes.
struct RecordingNotesEditor: View {
    @Environment(DemoStore.self) private var store
    let entryID: UUID
    var onReturnToday: (() -> Void)? = nil

    var body: some View {
        if let entry = store.recordings.first(where: { $0.id == entryID }) {
            NoteSignFlowView(recording: entry,
                             linkedEntry: entry.diaryEntryID.flatMap { id in store.diary.first { $0.id == id } },
                             onReturnToday: onReturnToday,
                             onRecordNow: { _ in })
        }
    }
}

/// Every stored lead on one sheet of paper. Pinch zooms time and voltage together.
struct FullSignalView: View {
    @Environment(DemoStore.self) private var store
    let entry: RecordingEntry
    var showsFindings = false
    @State private var findings = ResultFindings.loading
    @State private var display: DisplayTrace = .loading
    @State private var sharedFile: SharedFile?
    @State private var exportFailure: String?
    @State private var isPreparing = false

    private enum DisplayTrace: Equatable {
        case loading
        case ready([PaperLead])
        case unavailable
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.title3.weight(.semibold))
                Text("Check at \(entry.date, format: .dateTime.hour().minute())")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    statusLabel
                    Spacer(minLength: 8)
                    Text("\(formattedDuration(entry.duration)) recording").font(.footnote)
                }
                VStack(alignment: .leading, spacing: 6) {
                    statusLabel
                    Text("\(formattedDuration(entry.duration)) recording").font(.footnote)
                }
            }
            switch display {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unavailable:
                ContentUnavailableView("Signal unavailable", systemImage: "waveform.path.ecg")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready(let leads):
                ECGPaperStrip(
                    leads: leads,
                    highlights: changedSegments.map { PaperHighlight(start: $0.start, end: $0.end) },
                    showsPulse: true,
                    zoomable: true
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(.rect(cornerRadius: 24))
                if showsFindings, case .ready(let loaded) = findings, !loaded.segments.isEmpty {
                    Text(loaded.summary(childName: store.child.firstName, status: entry.status))
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Text("Scroll to see the whole check. Pinch to zoom.")
                    .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center)
            }
        }
        .padding(20)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(colors: [.baymoBackground, Color(light: 0xEAFEFF, dark: 0x19343B)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .navigationTitle("Full recording")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("CSV", action: exportCSV)
                    Button("PDF", action: exportPDF)
                } label: {
                    if isPreparing {
                        ProgressView()
                    } else {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                }
                .disabled(isPreparing)
                .accessibilityIdentifier("recording.export")
            }
        }
        .exportPresentation(file: $sharedFile, failure: $exportFailure)
        .task(id: entry.id) {
            display = .loading
            async let trace: Void = loadTrace()
            async let notes: Void = loadFindings()
            _ = await (trace, notes)
        }
    }

    private func loadTrace() async {
        let recording = store.recording(for: entry.id)
        let leads = await Task.detached(priority: .userInitiated) {
            Self.leads(from: recording)
        }.value
        guard !Task.isCancelled else { return }
        if let leads, !leads.isEmpty {
            display = .ready(leads)
        } else {
            display = .unavailable
        }
    }

    /// Every stored lead, in the order it was saved. The filter runs off the main actor.
    private nonisolated static func leads(from recording: ECGRecording?) -> [PaperLead]? {
        guard let display = recording.flatMap({ BeltMillivolts.forDisplay($0) }) else { return nil }
        let leads = display.channels.compactMap { channel -> PaperLead? in
            let waveform = channel.waveform
            guard waveform.sampleRate > 0, waveform.samples.count > 1 else { return nil }
            return PaperLead(
                name: channel.lead.rawValue,
                samples: waveform.samples,
                sampleRate: waveform.sampleRate,
                level: PaperTrace.level(of: waveform.samples)
            )
        }
        return leads.isEmpty ? nil : leads
    }

    private func exportCSV() {
        isPreparing = true
        Task {
            do {
                sharedFile = SharedFile(url: try await RecordingExporter.exportOne(entry, store: store))
            } catch {
                exportFailure = error.localizedDescription
            }
            isPreparing = false
        }
    }

    /// The PDF is drawn from the same millivolt copy as the strip. The CSV stays the saved recording.
    private func exportPDF() {
        isPreparing = true
        let entry = entry
        Task {
            do {
                let saved = store.recording(for: entry.id)
                let display = await Task.detached(priority: .userInitiated) {
                    saved.flatMap { BeltMillivolts.forDisplay($0) }
                }.value
                let data = await VisitReportPDF.render(recording: entry, store: store, display: display)
                let name = VisitReportPDF.fileName(childName: store.child.name, from: entry.date, to: entry.date)
                sharedFile = SharedFile(url: try await VisitReportPDF.write(data, named: name))
            } catch {
                exportFailure = error.localizedDescription
            }
            isPreparing = false
        }
    }

    private func loadFindings() async {
        guard showsFindings else { return }
        let loaded = await ResultFindings.load(entry.id, store: store)
        guard !Task.isCancelled else { return }
        findings = loaded
    }

    /// Black text with a coloured symbol, as in the design, so colour is never the only signal.
    private var statusLabel: some View {
        Label {
            Text(statusTitle)
        } icon: {
            Image(systemName: entry.status.parentSymbol).foregroundStyle(entry.status.parentColor)
        }
        .font(.body.weight(.semibold))
    }

    private var changedSegments: [RecordingFindings.Segment] {
        guard showsFindings, entry.status == .abnormal, case .ready(let loaded) = findings else { return [] }
        return loaded.segments
    }

    private var statusTitle: String {
        switch entry.status {
        case .notAnalyzed: "Recording saved"
        case .noChange: "All looks good"
        case .abnormal: "A change was found"
        case .unsure: "Unable to determine"
        }
    }
}

/// One pinch-zoomable sheet. Every lead shares the scroll. Only the visible span is drawn.
struct ECGPaperStrip: View {
    var leads: [PaperLead]
    var highlights: [PaperHighlight] = []
    var showsPulse = true
    var zoomable = true
    var followsTrailing = false
    var revision = 0

    @Environment(\.displayScale) private var displayScale
    @State private var zoom: CGFloat = 1
    @State private var scrollPosition = ScrollPosition(point: .zero)
    @State private var visible = CGRect.zero
    @State private var viewport = CGSize.zero
    @State private var pinch: Pinch?

    private struct Pinch {
        var zoom: CGFloat
        var anchorX: CGFloat
        var anchorY: CGFloat
        var location: CGPoint
    }

    private var duration: Double { leads.map(\.duration).max() ?? 0 }
    private var leadIn: Double { showsPulse ? PaperTrace.leadInSeconds : 0 }

    var body: some View {
        let millimetre = ScreenPaper.pointsPerMillimetre(pixelsPerPoint: displayScale)
        let pointsPerSecond = ScreenPaper.millimetresPerSecond * millimetre * zoom
        let rowHeight = ScreenPaper.rowHeight(pixelsPerPoint: displayScale) * zoom
        let width = max(CGFloat(leadIn + duration) * pointsPerSecond, 1)
        let height = max(rowHeight * CGFloat(max(leads.count, 1)), 1)
        ScrollView([.horizontal, .vertical]) {
            Color.clear
                .frame(width: width, height: height)
                .contentShape(Rectangle())
                .overlay(alignment: .topLeading) {
                    Canvas { context, size in
                        draw(
                            context: &context,
                            size: size,
                            pointsPerSecond: pointsPerSecond,
                            rowHeight: rowHeight,
                            millimetre: millimetre
                        )
                    }
                    .frame(width: max(visible.width, 1), height: max(visible.height, 1))
                    .offset(x: visible.minX, y: visible.minY)
                    .allowsHitTesting(false)
                }
        }
        .scrollPosition($scrollPosition)
        .scrollBounceBehavior(.basedOnSize)
        .background(Self.paper)
        .onScrollGeometryChange(for: CGRect.self) { geometry in
            geometry.visibleRect
        } action: { _, rect in
            visible = rect
        }
        .onScrollGeometryChange(for: CGSize.self) { geometry in
            geometry.containerSize
        } action: { _, size in
            viewport = size
        }
        .onChange(of: width) { _, newWidth in
            pinToEnd(width: newWidth)
        }
        .onChange(of: revision) { _, _ in
            pinToEnd(width: width)
        }
        .simultaneousGesture(magnify)
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let names = leads.map(\.name).joined(separator: ", ")
        if followsTrailing { return "Live ECG, leads \(names), the last 10 seconds" }
        if zoomable { return "Recorded ECG, leads \(names). Scroll to see the whole check. Pinch to zoom." }
        return "Recorded ECG, leads \(names)"
    }

    private func pinToEnd(width: CGFloat) {
        guard followsTrailing, width > 0 else { return }
        scrollPosition.scrollTo(point: CGPoint(x: max(0, width - viewport.width), y: visible.minY))
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard zoomable else { return }
                let location = value.startLocation
                if pinch == nil {
                    pinch = Pinch(
                        zoom: zoom,
                        anchorX: (visible.minX + location.x) / zoom,
                        anchorY: (visible.minY + location.y) / zoom,
                        location: location
                    )
                }
                guard let pinch else { return }
                let proposed = min(PaperTrace.maximumZoom, max(PaperTrace.minimumZoom, pinch.zoom * value.magnification))
                zoom = proposed
                scrollPosition.scrollTo(point: CGPoint(
                    x: max(0, pinch.anchorX * proposed - pinch.location.x),
                    y: max(0, pinch.anchorY * proposed - pinch.location.y)
                ))
            }
            .onEnded { _ in
                pinch = nil
            }
    }

    private func draw(context: inout GraphicsContext, size: CGSize, pointsPerSecond: CGFloat, rowHeight: CGFloat, millimetre: CGFloat) {
        guard size.width > 1, size.height > 1, visible.width > 1 else { return }
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Self.paper))
        let pointsPerMillivolt = ScreenPaper.pointsPerMillivolt(pixelsPerPoint: displayScale) * zoom
        for (index, lead) in leads.enumerated() {
            let rowY = CGFloat(index) * rowHeight
            let local = CGRect(x: 0, y: rowY - visible.minY, width: size.width, height: rowHeight)
            guard local.maxY > 0, local.minY < size.height else { continue }
            context.drawLayer { row in
                row.clip(to: Path(local))
                drawGrid(context: &row, rect: local, rowTop: rowY, millimetre: millimetre)
                drawHighlights(context: &row, rect: local, pointsPerSecond: pointsPerSecond)
                if showsPulse {
                    drawPulse(context: &row, midY: local.midY, pointsPerSecond: pointsPerSecond, pointsPerMillivolt: pointsPerMillivolt)
                }
                drawLead(lead, context: &row, rect: local, pointsPerSecond: pointsPerSecond, pointsPerMillivolt: pointsPerMillivolt)
            }
            let backing = CGRect(x: 4, y: local.midY - 11, width: 36, height: 22)
            context.fill(Path(roundedRect: backing, cornerRadius: 6), with: .color(Self.paper.opacity(0.9)))
            context.draw(
                Text(lead.name).font(.caption.weight(.semibold)),
                at: CGPoint(x: 8, y: local.midY),
                anchor: .leading
            )
        }
        drawTimes(context: &context, pointsPerSecond: pointsPerSecond)
        drawDifferenceLabels(context: &context, pointsPerSecond: pointsPerSecond)
    }

    private func drawGrid(context: inout GraphicsContext, rect: CGRect, rowTop: CGFloat, millimetre: CGFloat) {
        let spacing = millimetre * zoom
        guard spacing > 0.4 else { return }
        strokeGrid(context: &context, rect: rect, rowTop: rowTop, step: spacing, color: Self.minorGrid, width: 0.4)
        strokeGrid(context: &context, rect: rect, rowTop: rowTop, step: spacing * 5, color: Self.majorGrid, width: 0.8)
    }

    private func strokeGrid(context: inout GraphicsContext, rect: CGRect, rowTop: CGFloat, step: CGFloat, color: Color, width: CGFloat) {
        var path = Path()
        var x = floor(visible.minX / step) * step
        while x <= visible.maxX + 0.01 {
            let localX = x - visible.minX
            path.move(to: CGPoint(x: localX, y: rect.minY))
            path.addLine(to: CGPoint(x: localX, y: rect.maxY))
            x += step
        }
        var y = floor(rowTop / step) * step
        let rowBottom = rowTop + rect.height
        while y <= rowBottom + 0.01 {
            let localY = y - visible.minY
            if localY >= rect.minY - 0.01 && localY <= rect.maxY + 0.01 {
                path.move(to: CGPoint(x: rect.minX, y: localY))
                path.addLine(to: CGPoint(x: rect.maxX, y: localY))
            }
            y += step
        }
        context.stroke(path, with: .color(color), lineWidth: width)
    }

    private func drawHighlights(context: inout GraphicsContext, rect: CGRect, pointsPerSecond: CGFloat) {
        for mark in highlights where mark.end > mark.start {
            let x0 = CGFloat(leadIn + mark.start) * pointsPerSecond - visible.minX
            let x1 = CGFloat(leadIn + mark.end) * pointsPerSecond - visible.minX
            let band = CGRect(x: x0, y: rect.minY, width: max(0, x1 - x0), height: rect.height)
            context.fill(Path(band), with: .color(Color.baymoAttention.opacity(0.22)))
        }
    }

    private func drawPulse(context: inout GraphicsContext, midY: CGFloat, pointsPerSecond: CGFloat, pointsPerMillivolt: CGFloat) {
        let times = [0, PaperTrace.pulseStart, PaperTrace.pulseStart, PaperTrace.pulseEnd, PaperTrace.pulseEnd, leadIn]
        let volts = [0, 0, 1, 1, 0, 0]
        var path = Path()
        for (offset, time) in times.enumerated() {
            let point = CGPoint(
                x: CGFloat(time) * pointsPerSecond - visible.minX,
                y: midY - CGFloat(volts[offset]) * pointsPerMillivolt
            )
            offset == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        context.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
    }

    private func drawLead(_ lead: PaperLead, context: inout GraphicsContext, rect: CGRect, pointsPerSecond: CGFloat, pointsPerMillivolt: CGFloat) {
        let viewStart = Double(visible.minX / pointsPerSecond) - leadIn
        let viewEnd = Double((visible.minX + rect.width) / pointsPerSecond) - leadIn
        let start = max(0, viewStart)
        let end = min(lead.duration, viewEnd)
        guard end > start else { return }
        let left = CGFloat(leadIn + start) * pointsPerSecond - visible.minX
        let right = CGFloat(leadIn + end) * pointsPerSecond - visible.minX
        let count = max(1, Int((right - left) * displayScale))
        let columns = PaperTrace.columns(
            samples: lead.samples,
            sampleRate: lead.sampleRate,
            level: lead.level,
            from: start,
            to: end,
            count: count
        )
        guard !columns.isEmpty, right > left else { return }
        var spine = Path()
        var vertical = Path()
        var started = false
        let mid = rect.midY
        for (offset, column) in columns.enumerated() where column.low.isFinite {
            let x = left + (right - left) * (CGFloat(offset) + 0.5) / CGFloat(columns.count)
            let high = mid - CGFloat(column.high) * pointsPerMillivolt
            let low = mid - CGFloat(column.low) * pointsPerMillivolt
            let centre = CGPoint(x: x, y: (high + low) / 2)
            if started {
                spine.addLine(to: centre)
            } else {
                spine.move(to: centre)
                started = true
            }
            if column.high - column.low > 0.000_001 {
                vertical.move(to: CGPoint(x: x, y: high))
                vertical.addLine(to: CGPoint(x: x, y: low))
            }
        }
        let style = StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
        context.stroke(spine, with: .color(.black), style: style)
        context.stroke(vertical, with: .color(.black), style: style)
    }

    private func drawTimes(context: inout GraphicsContext, pointsPerSecond: CGFloat) {
        let first = Int(floor(Double(visible.minX / pointsPerSecond) - leadIn))
        let last = Int(ceil(Double((visible.minX + visible.width) / pointsPerSecond) - leadIn))
        guard last >= first else { return }
        for second in first...last where second >= 0 {
            let x = CGFloat(leadIn + Double(second)) * pointsPerSecond - visible.minX
            let label = String(format: "%d:%02d", second / 60, second % 60)
            context.draw(
                Text(label).font(.caption2.monospacedDigit()).foregroundStyle(.secondary),
                at: CGPoint(x: x + 2, y: 8),
                anchor: .leading
            )
        }
    }

    private func drawDifferenceLabels(context: inout GraphicsContext, pointsPerSecond: CGFloat) {
        for mark in highlights where mark.end > mark.start {
            let x = CGFloat(leadIn + mark.start) * pointsPerSecond - visible.minX
            guard x < visible.width, x + 120 > 0 else { continue }
            context.draw(
                Text("Different here").font(.caption.bold()).foregroundStyle(.primary),
                at: CGPoint(x: max(8, x + 4), y: 22),
                anchor: .leading
            )
        }
    }

    private static let paper = Color(red: 1, green: 0.97, blue: 0.97)
    private static let minorGrid = Color(red: 1, green: 0.82, blue: 0.82)
    private static let majorGrid = Color(red: 0.96, green: 0.6, blue: 0.6)
}
