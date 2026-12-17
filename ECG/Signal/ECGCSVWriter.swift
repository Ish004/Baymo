import Foundation

/// Writes a recording as the CSV the parser reads back, plus the index of an export.
/// Numbers always use "." as the decimal separator, whatever the locale.
nonisolated enum ECGCSVWriter {
    static let indexHeader = "file,start,device,device_model,duration_s,status,heart_rate,analyzer,signs,note"

    static func csv(for recording: ECGRecording, entry: RecordingEntry?) -> String {
        var lines: [String] = []
        let rate = recording.channels.first?.waveform.sampleRate ?? 0
        let rateText: String
        if !rate.isFinite { rateText = "0" }
        else if rate == rate.rounded() && abs(rate) < 1e9 { rateText = String(Int(rate)) }
        else { rateText = String(format: "%.4f", rate) }
        lines.append("# sampleRate=\(rateText)")
        let unit = recording.acquisition?.unit
        lines.append("# units=\(unit.flatMap { $0.isEmpty ? nil : $0 } ?? "mV")")
        lines.append("# device=\(singleLine(recording.deviceModel ?? recording.device.title))")
        lines.append("# start=\(isoString(recording.startDate))")
        lines.append("# origin=\((recording.origin ?? entry?.origin ?? .unknown).rawValue)")
        if let entry {
            lines.append("# status=\(entry.status.rawValue)")
            if entry.status != .notAnalyzed { lines.append("# heartRate=\(entry.heartRate)") }
            if let analyzer = entry.analyzerVersion {
                lines.append("# analyzer=\(singleLine(analyzer))")
            }
            let signs = signsText(entry)
            if !signs.isEmpty { lines.append("# signs=\(signs)") }
        }
        lines.append(recording.channels.map(\.lead.rawValue).joined(separator: ","))
        let rows = recording.channels.map(\.waveform.samples.count).min() ?? 0
        for row in 0..<rows {
            lines.append(recording.channels.map { String(format: "%.4f", $0.waveform.samples[row]) }.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func fileName(for entry: RecordingEntry) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd_HHmm"
        let id = entry.id.uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(6)
        return "\(formatter.string(from: entry.date))_\(id).csv"
    }

    /// One line of `recordings.csv`.
    struct IndexRow {
        var entry: RecordingEntry
        /// Empty when the recording has no signal.
        var file: String
        var deviceModel: String?
        /// When the recording began, matching the file's `# start=`.
        var start: Date

        init(entry: RecordingEntry, recording: ECGRecording?, file: String) {
            self.entry = entry
            self.file = file
            deviceModel = recording?.deviceModel
            // Without a signal, the entry's date is when the recording finished.
            start = recording?.startDate ?? entry.date.addingTimeInterval(-entry.duration)
        }
    }

    static func index(_ rows: [IndexRow]) -> String {
        var lines = [indexHeader]
        for row in rows {
            let entry = row.entry
            let fields = [
                row.file,
                isoString(row.start),
                entry.device.rawValue,
                row.deviceModel ?? "",
                String(Int(entry.duration.rounded())),
                entry.status.rawValue,
                entry.status == .notAnalyzed ? "" : String(entry.heartRate),
                entry.analyzerVersion ?? "",
                signsText(entry),
                entry.notes,
            ]
            lines.append(fields.map(quoted).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func signsText(_ entry: RecordingEntry) -> String {
        entry.notedSymptoms.map(\.rawValue).joined(separator: ";")
    }

    private static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }

    /// Comment lines must stay on one line.
    private static func singleLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
    }

    private static func quoted(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
