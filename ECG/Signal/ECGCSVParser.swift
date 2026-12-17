import Foundation

/// Why a file couldn't be read. Shown to the facilitator.
nonisolated enum ECGFileError: LocalizedError, Equatable {
    case empty
    case noKnownColumns
    case noSampleRate
    case unevenRow(line: Int)
    case notANumber(line: Int)
    case unknownUnits(String)

    var errorDescription: String? {
        switch self {
        case .empty: String(localized: "The file has no samples.")
        case .noKnownColumns: String(localized: "No ECG columns found. Name them I, II, III, aVR, aVL, aVF, V1–V6, or RA, LA, LL, V1.")
        case .noSampleRate: String(localized: "Add \"# sampleRate=500\" at the top, or a time column.")
        case .unevenRow(let line): String(localized: "Line \(line) has a different number of values than the header.")
        case .notANumber(let line): String(localized: "Line \(line) has a value that isn't a number.")
        case .unknownUnits(let units): String(localized: "Unknown units \"\(units)\". Use mV, uV or V.")
        }
    }
}

/// Reads an ECG from CSV:
///
/// ```
/// # sampleRate=500       required unless there is a time column
/// # units=mV             mV (default), uV or V
/// # device=RCBE vest v1  optional, shown to the doctor
/// I,II,V1                lead names, or electrodes RA,LA,LL,V1
/// 0.012,0.034,-0.010
/// ```
///
/// Also reads CSV exported from PhysioNet (quoted headers, a units row, an "Elapsed time" column)
/// and files saved by Excel (a byte-order mark, CRLF, `;` with decimal commas).
nonisolated enum ECGCSVParser {
    private enum Column: Equatable {
        case time
        case lead(ECGLead)
        case electrode(Electrode)
        case ignored

        init(_ title: String) {
            var key = title.uppercased().replacingOccurrences(of: " ", with: "")
            if key.hasPrefix("LEAD") { key.removeFirst(4) }
            switch key {
            case "TIME", "T", "SECONDS", "ELAPSEDTIME": self = .time
            case "RA": self = .electrode(.ra)
            case "LA": self = .electrode(.la)
            case "LL": self = .electrode(.ll)
            case "I", "MLI": self = .lead(.i)
            case "II", "MLII": self = .lead(.ii)
            case "III", "MLIII": self = .lead(.iii)
            case "AVR": self = .lead(.aVR)
            case "AVL": self = .lead(.aVL)
            case "AVF": self = .lead(.aVF)
            case "V1": self = .lead(.v1)
            case "V2": self = .lead(.v2)
            case "V3": self = .lead(.v3)
            case "V4": self = .lead(.v4)
            case "V5": self = .lead(.v5)
            case "V6": self = .lead(.v6)
            default: self = .ignored
            }
        }
    }

    static func parse(_ text: String, name: String, device: RecordingDevice, startDate: Date = .now) throws -> ECGRecording {
        let normalized = text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var sampleRate: Double?
        var fileScale = 1.0
        var deviceModel: String?
        var recordedAt: Date?
        var origin: RecordingOrigin?
        var header: [Column]?
        var columnScales: [Double]?
        var delimiter: Character = ","
        var rows: [(line: Int, cells: [String])] = []

        for (offset, rawLine) in normalized.components(separatedBy: "\n").enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#") {
                let setting = line.dropFirst().split(separator: "=", maxSplits: 1)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                guard setting.count == 2 else { continue }
                switch setting[0].lowercased() {
                case "samplerate": sampleRate = finite(setting[1])
                case "units":
                    guard let scale = unitScale(setting[1]) else { throw ECGFileError.unknownUnits(setting[1]) }
                    fileScale = scale
                case "device": deviceModel = setting[1]
                case "start":
                    let formatter = ISO8601DateFormatter()
                    recordedAt = formatter.date(from: setting[1])
                    if recordedAt == nil {
                        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                        recordedAt = formatter.date(from: setting[1])
                    }
                case "origin": origin = RecordingOrigin(rawValue: setting[1])
                default: break
                }
                continue
            }
            if header == nil {
                delimiter = line.contains(";") ? ";" : (line.contains("\t") ? "\t" : ",")
                header = cells(of: line, delimiter: delimiter).map(Column.init)
                continue
            }
            let lineCells = cells(of: line, delimiter: delimiter)
            // PhysioNet puts a row of units under the header, e.g. 'hh:mm:ss.mmm','mV','mV'.
            let isUnitsRow = rows.isEmpty && columnScales == nil
                && lineCells.contains { unitScale($0) != nil }
                && lineCells.allSatisfy { number($0, delimiter: delimiter) == nil && seconds(fromTime: $0) == nil }
            if isUnitsRow {
                columnScales = lineCells.map { unitScale($0) ?? fileScale }
                continue
            }
            rows.append((offset + 1, lineCells))
        }

        guard let header, !rows.isEmpty else { throw ECGFileError.empty }

        var values = [[Double]](repeating: [], count: header.count)
        for (line, cells) in rows {
            guard cells.count == header.count else { throw ECGFileError.unevenRow(line: line) }
            for (index, column) in header.enumerated() where column != .ignored {
                if column == .time {
                    guard let time = number(cells[index], delimiter: delimiter) ?? seconds(fromTime: cells[index]) else {
                        throw ECGFileError.notANumber(line: line)
                    }
                    values[index].append(time)
                } else {
                    guard let value = number(cells[index], delimiter: delimiter) else {
                        throw ECGFileError.notANumber(line: line)
                    }
                    let scale = columnScales.flatMap { index < $0.count ? $0[index] : nil } ?? fileScale
                    values[index].append(value * scale)
                }
            }
        }

        let electrodeMode = [Electrode.ra, .la, .ll].allSatisfy { header.contains(.electrode($0)) }
        let hasLeads = header.contains { if case .lead = $0 { true } else { false } }
        guard electrodeMode || hasLeads else { throw ECGFileError.noKnownColumns }

        if sampleRate == nil, let timeIndex = header.firstIndex(of: .time) {
            let times = values[timeIndex]
            if times.count > 1, let first = times.first, let last = times.last, last > first {
                sampleRate = Double(times.count - 1) / (last - first)
            }
        }
        guard let sampleRate, sampleRate > 0 else { throw ECGFileError.noSampleRate }

        func trace(_ column: Column) -> [Double]? {
            header.firstIndex(of: column).map { values[$0] }
        }
        func channel(_ lead: ECGLead, _ samples: [Double]) -> ECGChannel {
            ECGChannel(lead: lead, waveform: Waveform(samples: samples.map { Float($0) }, sampleRate: sampleRate))
        }

        var channels: [ECGChannel] = []
        if electrodeMode, let ra = trace(.electrode(.ra)), let la = trace(.electrode(.la)), let ll = trace(.electrode(.ll)) {
            channels.append(channel(.i, zip(la, ra).map { $0 - $1 }))
            channels.append(channel(.ii, zip(ll, ra).map { $0 - $1 }))
            // The V1 electrode is measured against the average of the limb electrodes.
            if let v1 = trace(.lead(.v1)) {
                channels.append(channel(.v1, v1.indices.map { v1[$0] - (ra[$0] + la[$0] + ll[$0]) / 3 }))
            }
        } else {
            for (index, column) in header.enumerated() {
                if case .lead(let lead) = column, !channels.contains(where: { $0.lead == lead }) {
                    channels.append(channel(lead, values[index]))
                }
            }
        }

        return ECGRecording(
            device: device,
            deviceModel: deviceModel ?? name,
            startDate: recordedAt ?? startDate,
            channels: channels,
            origin: origin
        )
    }

    private static func cells(of line: String, delimiter: Character) -> [String] {
        line.split(separator: delimiter, omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
        }
    }

    /// A finite number, allowing a decimal comma when values are separated by `;`.
    /// `nan` and `inf` are rejected: they are common missing-value markers in exports.
    private static func number(_ text: String, delimiter: Character) -> Double? {
        if let value = finite(text) { return value }
        guard delimiter == ";" else { return nil }
        return finite(text.replacingOccurrences(of: ",", with: "."))
    }

    private static func finite(_ text: String) -> Double? {
        Double(text).flatMap { $0.isFinite ? $0 : nil }
    }

    /// mV is 1. Nil when the text isn't a unit we know.
    private static func unitScale(_ text: String) -> Double? {
        switch text.lowercased() {
        case "mv": 1
        case "uv", "µv", "μv": 0.001
        case "v": 1000
        case "adc counts", "counts": 1
        default: nil
        }
    }

    /// "0:00.003" or "1:02:03.5" in seconds.
    private static func seconds(fromTime text: String) -> Double? {
        let parts = text.split(separator: ":")
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = finite(String(part)) else { return nil }
            total = total * 60 + value
        }
        return total
    }
}
