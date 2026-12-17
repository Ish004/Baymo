import Foundation

/// A vest export in millivolts. Baymo's own CSV is left to `ECGCSVParser`; this reads the two
/// shapes a vest file actually arrives in: raw `Lead_*_raw` columns, and a GE Sapphire XML rhythm.
nonisolated struct VestExport: Sendable, Equatable {
    struct Channel: Sendable, Equatable {
        var lead: String
        var samples: [Float]
    }

    var name: String
    var sampleRate: Double
    var channels: [Channel]
    /// False when the file had counts and no unit, so the amplitude is only scaled for display.
    var amplitudeCalibrated: Bool
    var deviceModel: String

    /// Nil when `text` is not one of these vest exports. Throws when it is, but cannot be read.
    static func decode(text: String, name: String) throws -> VestExport? {
        if text.contains("<ecgWaveform") {
            return try decodeXML(text, name: name)
        }
        if looksLikeRawCSV(text) {
            return try decodeRawCSV(text, name: name)
        }
        return nil
    }

    static func decode(file url: URL) throws -> VestExport? {
        let text = try String(contentsOf: url, encoding: .utf8)
        return try decode(text: text, name: url.deletingPathExtension().lastPathComponent)
    }

    static func looksLikeRawCSV(_ text: String) -> Bool {
        for line in lines(of: text) where !line.hasPrefix("#") {
            return columns(of: line).contains { canonicalLead($0) != nil && $0.uppercased().contains("_RAW") }
        }
        return false
    }

    /// `Lead_II_raw`, `II`, `aVR` and the other names Baymo already stores.
    static func canonicalLead(_ title: String) -> String? {
        var key = title.uppercased().replacingOccurrences(of: " ", with: "")
        if key.hasPrefix("LEAD") { key.removeFirst(4) }
        if key.hasPrefix("_") { key.removeFirst() }
        if key.hasSuffix("_RAW") { key.removeLast(4) }
        switch key {
        case "I", "MLI": return "I"
        case "II", "MLII": return "II"
        case "III", "MLIII": return "III"
        case "AVR": return "aVR"
        case "AVL": return "aVL"
        case "AVF": return "aVF"
        case "V1", "V2", "V3", "V4", "V5", "V6": return key
        default: return nil
        }
    }
}

nonisolated enum VestExportError: LocalizedError {
    case malformed(String)

    var errorDescription: String? {
        switch self {
        case .malformed(let reason): reason
        }
    }
}

extension VestExport {
    fileprivate static func decodeRawCSV(_ text: String, name: String) throws -> VestExport {
        var sampleRate = 1000.0
        var scaleToMillivolts: Double?
        var device = "Vest raw CSV (uncalibrated amplitude)"
        var header: [String]?
        var rows: [[String]] = []

        for (offset, line) in lines(of: text).enumerated() {
            if line.hasPrefix("#") {
                let setting = line.dropFirst().split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard setting.count == 2 else { continue }
                switch setting[0].lowercased() {
                case "samplerate":
                    guard let rate = Double(setting[1]), rate > 0, rate.isFinite else {
                        throw VestExportError.malformed("The sample rate isn't a number.")
                    }
                    sampleRate = rate
                case "units":
                    guard let scale = unitScale(of: setting[1]) else {
                        throw VestExportError.malformed("Unknown units \"\(setting[1])\". Use mV, uV or V.")
                    }
                    scaleToMillivolts = scale
                case "device":
                    device = setting[1]
                default:
                    break
                }
                continue
            }
            if header == nil {
                header = columns(of: line)
                continue
            }
            let cells = columns(of: line)
            if cells.count != header?.count {
                throw VestExportError.malformed("Line \(offset + 1) has a different number of values than the header.")
            }
            rows.append(cells)
        }

        guard let header, !rows.isEmpty else {
            throw VestExportError.malformed("The file has no samples.")
        }

        var channels: [Channel] = []
        for (index, title) in header.enumerated() {
            guard let lead = canonicalLead(title), title.uppercased().contains("_RAW") || scaleToMillivolts != nil else { continue }
            guard channels.contains(where: { $0.lead == lead }) == false else { continue }
            var counts: [Double] = []
            counts.reserveCapacity(rows.count)
            for (rowIndex, row) in rows.enumerated() {
                guard let value = Double(row[index].replacingOccurrences(of: ",", with: ".")), value.isFinite else {
                    throw VestExportError.malformed("Line \(rowIndex + 2) has a value that isn't a number.")
                }
                counts.append(value)
            }
            let samples = scaleToMillivolts.map { scale in counts.map { Float($0 * scale) } } ?? uncalibratedMillivolts(counts)
            channels.append(Channel(lead: lead, samples: samples))
        }
        guard !channels.isEmpty else {
            throw VestExportError.malformed("No ECG columns found.")
        }
        if scaleToMillivolts != nil, device == "Vest raw CSV (uncalibrated amplitude)" {
            device = "Vest CSV export"
        }
        return VestExport(name: name, sampleRate: sampleRate, channels: channels, amplitudeCalibrated: scaleToMillivolts != nil, deviceModel: device)
    }

    fileprivate static func decodeXML(_ text: String, name: String) throws -> VestExport {
        let groups = text.components(separatedBy: "<ecgWaveformMXG")
        var best: [(lead: String, samples: [Float])] = []
        var bestRate = 1000.0
        for group in groups.dropFirst() {
            let rate = attribute("V", in: element("sampleRate", in: group)).flatMap(Double.init) ?? bestRate
            var waves: [(lead: String, samples: [Float])] = []
            for body in elements("ecgWaveform", in: group) {
                let encoding = attribute("encoding", in: body) ?? "8bit"
                guard encoding == "8bit" else { continue }
                guard let lead = attribute("lead", in: body).flatMap(canonicalLead),
                      let scale = attribute("S", in: body).flatMap(Double.init),
                      let values = attribute("V", in: body) else { continue }
                let samples = reconstruct(deltas: values, microvoltsPerCount: scale)
                guard !samples.isEmpty, !samples.allSatisfy({ $0 == 0 }) else { continue }
                waves.append((lead, samples))
            }
            if let count = waves.map(\.samples.count).max(), count > (best.map(\.samples.count).max() ?? 0) {
                best = waves
                bestRate = rate
            }
        }
        guard !best.isEmpty else {
            throw VestExportError.malformed("The XML file has no ECG rhythm.")
        }
        return VestExport(
            name: name,
            sampleRate: bestRate,
            channels: best.map { Channel(lead: $0.lead, samples: $0.samples) },
            amplitudeCalibrated: true,
            deviceModel: "Vest XML export"
        )
    }

    /// 8-bit successive differences, then microvolts to millivolts.
    fileprivate static func reconstruct(deltas text: String, microvoltsPerCount: Double) -> [Float] {
        let factor = Float(microvoltsPerCount / 1000)
        var accumulated = 0
        var samples: [Float] = []
        for piece in text.split(separator: " ") {
            guard let delta = Int(piece) else { continue }
            accumulated += delta
            samples.append(Float(accumulated) * factor)
        }
        return samples
    }

    /// Remove the median, then scale so a typical peak sits near 0.5 mV. The file does not say how many microvolts a count is.
    fileprivate static func uncalibratedMillivolts(_ counts: [Double]) -> [Float] {
        guard !counts.isEmpty else { return [] }
        let median = counts.sorted()[counts.count / 2]
        let centered = counts.map { $0 - median }
        let magnitudes = centered.map(abs).sorted()
        let index = min(magnitudes.count - 1, Int((Double(magnitudes.count - 1) * 0.99).rounded()))
        let peak = magnitudes[index]
        guard peak > 0 else { return Array(repeating: 0, count: counts.count) }
        let scale = 0.5 / peak
        return centered.map { Float($0 * scale) }
    }

    fileprivate static func unitScale(of units: String) -> Double? {
        switch units.trimmingCharacters(in: .whitespaces).lowercased() {
        case "mv": return 1
        case "uv", "µv": return 0.001
        case "v": return 1000
        default: return nil
        }
    }

    fileprivate static func lines(of text: String) -> [String] {
        text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    fileprivate static func columns(of line: String) -> [String] {
        let delimiter: Character = line.contains(";") ? ";" : (line.contains("\t") ? "\t" : ",")
        return line.split(separator: delimiter, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    fileprivate static func elements(_ name: String, in text: String) -> [String] {
        var found: [String] = []
        var rest = text[...]
        let start = "<\(name)"
        while let range = rest.range(of: start) {
            rest = rest[range.upperBound...]
            guard let end = rest.firstIndex(of: ">") else { break }
            found.append(String(rest[..<end]))
            rest = rest[rest.index(after: end)...]
        }
        return found
    }

    fileprivate static func element(_ name: String, in text: String) -> String {
        elements(name, in: text).first ?? ""
    }

    fileprivate static func attribute(_ name: String, in body: String) -> String? {
        guard let range = body.range(of: "\(name)=\"") else { return nil }
        let rest = body[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }
}
