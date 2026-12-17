import Foundation

/// A decoded vest export, looped and resampled onto the 250 Hz links.
nonisolated struct VestStrip: Sendable, Identifiable, Equatable {
    var id: String
    var name: String
    var sampleRate: Double
    var channels: [VestExport.Channel]

    init(export: VestExport) {
        id = export.name
        name = export.name
        sampleRate = export.sampleRate
        channels = export.channels
    }

    static func loadBundled(in bundle: Bundle = .main) -> [VestStrip] {
        let extensions = ["csv", "xml", "Xml"]
        let urls = extensions.flatMap { bundle.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
        var seen = Set<String>()
        return urls.compactMap { url -> VestStrip? in
            guard seen.insert(url.lastPathComponent).inserted else { return nil }
            guard let export = try? VestExport.decode(file: url).flatMap({ $0 }) else { return nil }
            return VestStrip(export: export)
        }
        .sorted { $0.name < $1.name }
    }

    /// Millivolts at one 250 Hz frame. Missing limb leads are derived from I and II. The strip loops.
    func value(lead: String, outputFrame: Int, outputRate: Double) -> Float {
        let series = samples(for: lead)
        guard series.count > 1, sampleRate > 0, outputRate > 0 else { return series.first ?? 0 }
        let position = Double(outputFrame) * sampleRate / outputRate
        let length = Double(series.count)
        var wrapped = position.truncatingRemainder(dividingBy: length)
        if wrapped < 0 { wrapped += length }
        let index = Int(wrapped) % series.count
        let next = (index + 1) % series.count
        let fraction = Float(wrapped - Double(index))
        return series[index] * (1 - fraction) + series[next] * fraction
    }

    func bleFixture() -> VestBLEFixture {
        let nativeCount = channels.map(\.samples.count).max() ?? 1
        let frames = max(1, Int((Double(nativeCount) * Double(VestBLE.sampleRateHz) / sampleRate).rounded()))
        var samples: [Int16] = []
        samples.reserveCapacity(frames * Int(VestBLE.channelCount))
        for frame in 0 ..< frames {
            for lead in VestBLE.leads {
                let microvolts = value(lead: lead, outputFrame: frame, outputRate: Double(VestBLE.sampleRateHz)) * 1000
                samples.append(Int16(clamping: Int(microvolts.rounded())))
            }
        }
        return VestBLEFixture(id: id, frameCount: frames, samples: samples)
    }

    private func samples(for lead: String) -> [Float] {
        if let stored = channels.first(where: { $0.lead == lead })?.samples, !stored.isEmpty {
            return stored
        }
        guard let i = channels.first(where: { $0.lead == "I" })?.samples,
              let ii = channels.first(where: { $0.lead == "II" })?.samples,
              !i.isEmpty, !ii.isEmpty else { return [] }
        let count = min(i.count, ii.count)
        switch lead {
        case "III":
            return (0 ..< count).map { ii[$0] - i[$0] }
        case "aVR":
            return (0 ..< count).map { -(i[$0] + ii[$0]) / 2 }
        default:
            return []
        }
    }
}
