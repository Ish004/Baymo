import Foundation
@testable import ECG

/// Test-target helpers that push a folder of CSV recordings through the signal check and the rules.
nonisolated enum DatasetRun {
    static let resultsFile = "dataset-results.csv"
    static let header = "file,patient,icd10,passed,failed_step,best_lead,heart_rate,beats,baseline_file,status_vs_baseline,bad_leads,loose_electrodes,duration_s"

    /// The `# key=value` lines of a CSV.
    static func comments(in text: String) -> [String: String] {
        var found: [String: String] = [:]
        for raw in text.replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("#") else { continue }
            let parts = line.dropFirst().split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty else { continue }
            found[parts[0]] = parts[1]
        }
        return found
    }

    /// Every later file of a patient with the patient's first file (by name) as its baseline.
    static func baselinePairs(_ files: [(file: String, patient: String?)]) -> [(baseline: String, later: String)] {
        var byPatient: [String: [String]] = [:]
        for item in files {
            guard let patient = item.patient, !patient.isEmpty else { continue }
            byPatient[patient, default: []].append(item.file)
        }
        var pairs: [(baseline: String, later: String)] = []
        for patient in byPatient.keys.sorted() {
            let names = byPatient[patient]!.sorted()
            for later in names.dropFirst() { pairs.append((names[0], later)) }
        }
        return pairs
    }

    private struct Checked {
        var file: String
        var patient: String?
        var icd10: String
        var recording: ECGRecording?
        var quality: QualityReport?
        var failedStep: String?
        var passed: Bool { failedStep == nil }
        /// Judged leads whose channel isn't usable, in lead order.
        var badLeads: [ECGLead] {
            guard let quality else { return [] }
            return ECGLead.allCases.filter { quality.channelQuality[$0].map { $0 != .usable } ?? false }
        }
        var isShort: Bool { (recording?.duration ?? 0) < RecordingQualityCheck.minimumDuration }
    }

    static func run(folder: URL) throws -> (rows: [String], summary: String) {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.lowercased().hasSuffix(".csv") && $0 != resultsFile }
            .sorted()

        var checked: [Checked] = []
        for name in names {
            let text = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
            let meta = text.map(comments(in:)) ?? [:]
            var item = Checked(file: name, patient: meta["patient"], icd10: meta["icd10"] ?? "")
            if let text, let recording = try? ECGCSVParser.parse(text, name: name, device: .vest) {
                let quality = RecordingQualityCheck.evaluate(recording)
                item.recording = recording
                item.quality = quality
                if let layer = quality.failedLayer { item.failedStep = String(describing: layer) }
            } else {
                item.failedStep = "unreadable"
            }
            checked.append(item)
        }

        let pairs = baselinePairs(checked.map { ($0.file, $0.patient) })
        let baselineOf = Dictionary(pairs.map { ($0.later, $0.baseline) }, uniquingKeysWith: { first, _ in first })
        let byFile = Dictionary(checked.map { ($0.file, $0) }, uniquingKeysWith: { first, _ in first })
        let analyzer = RuleBasedAnalyzer()

        var rows: [String] = []
        var statusCounts: [String: Int] = [:]
        var notCompared: [String: Int] = [:]
        for item in checked {
            var baselineFile = ""
            var status = ""
            if let name = baselineOf[item.file] {
                baselineFile = name
                if item.passed, let recording = item.recording, let quality = item.quality {
                    if let base = byFile[name], base.passed, let baseRecording = base.recording,
                       let baseRate = base.quality?.beats.heartRate {
                        let baseline = Baseline(
                            recordedAt: baseRecording.startDate, heartRate: Int(baseRate.rounded()),
                            source: "Dataset baseline", device: .vest, recording: baseRecording
                        )
                        status = analyzer.result(for: recording, quality: quality, baseline: baseline).status.rawValue
                        statusCounts[status, default: 0] += 1
                    } else {
                        status = "no_baseline"
                        notCompared["baseline failed the check", default: 0] += 1
                    }
                } else {
                    notCompared["later recording failed the check", default: 0] += 1
                }
            }
            let badLeads: String = item.badLeads.map(\.rawValue).joined(separator: ";")
            let looseElectrodes: String = item.quality?.looseElectrodes.map(\.code).joined(separator: ";") ?? ""
            let duration: String = item.recording.map { String(format: "%.1f", $0.duration) } ?? ""
            let fields: [String] = [
                item.file, item.patient ?? "", item.icd10, item.passed ? "true" : "false", item.failedStep ?? "",
                item.quality?.bestLead?.rawValue ?? "",
                item.quality?.beats.heartRate.map { String(format: "%.1f", $0) } ?? "",
                item.quality.map { String($0.beats.beatCount) } ?? "",
                baselineFile, status, badLeads, looseElectrodes, duration,
            ]
            rows.append(fields.map(quoted).joined(separator: ","))
        }
        try ([header] + rows).joined(separator: "\n").appending("\n")
            .write(to: folder.appendingPathComponent(resultsFile), atomically: true, encoding: .utf8)

        return (rows, summary(checked, statusCounts, notCompared))
    }

    private static func summary(_ checked: [Checked], _ statusCounts: [String: Int], _ notCompared: [String: Int]) -> String {
        let total = checked.count
        let passed = checked.filter(\.passed).count
        var lines = ["Dataset run: \(total) recordings"]
        let percent = total == 0 ? 0 : Double(passed) / Double(total) * 100
        lines.append(String(format: "Passed the signal check: %d (%.1f%%)", passed, percent))
        var failures: [String: Int] = [:]
        for item in checked { if let step = item.failedStep { failures[step, default: 0] += 1 } }
        for step in failures.keys.sorted() { lines.append("  failed at \(step): \(failures[step]!)") }

        let minimum = Int(RecordingQualityCheck.minimumDuration)
        let readable = checked.filter { $0.recording != nil }
        let short = readable.filter(\.isShort)
        let long = readable.filter { !$0.isShort }
        let longFailures = long.filter { !$0.passed }
        lines.append("Failed, shorter than \(minimum) s: \(short.filter { !$0.passed }.count) of \(short.count)")
        lines.append("Failed, \(minimum) s or longer: \(longFailures.count) of \(long.count)")
        var leadCounts: [ECGLead: Int] = [:]
        for item in longFailures { for lead in item.badLeads { leadCounts[lead, default: 0] += 1 } }
        let commonLeads = leadCounts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.rawValue < $1.key.rawValue }
            .map { "\($0.key.rawValue)=\($0.value)" }.joined(separator: " ")
        lines.append("Most common bad leads, failures of \(minimum) s or longer: \(commonLeads.isEmpty ? "none" : commonLeads)")

        func isCHD(_ item: Checked) -> Bool {
            item.icd10.split(separator: ";").contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("Q2") }
        }
        func rates(_ items: [Checked]) -> [Double] { items.compactMap { $0.quality?.beats.heartRate } }
        let withRate = checked.filter(\.passed)
        lines.append("Median heart rate, CHD (Q2): \(median(rates(withRate.filter(isCHD))))")
        lines.append("Median heart rate, others: \(median(rates(withRate.filter { !isCHD($0) })))")
        let statuses = statusCounts.keys.sorted().map { "\($0)=\(statusCounts[$0]!)" }.joined(separator: " ")
        lines.append("Later records vs baseline: \(statuses.isEmpty ? "none" : statuses)")
        let skipped = notCompared.keys.sorted().map { "\($0)=\(notCompared[$0]!)" }.joined(separator: ", ")
        lines.append("Later records not compared: \(skipped.isEmpty ? "none" : skipped)")
        return lines.joined(separator: "\n")
    }

    private static func median(_ values: [Double]) -> String {
        guard !values.isEmpty else { return "n/a" }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        let value = sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
        return String(format: "%.1f bpm (n=%d)", value, values.count)
    }

    private static func quoted(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
