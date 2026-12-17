import Foundation

/// A recording read from a file, standing in for a device.
nonisolated struct LoadedRecording: Sendable {
    var name: String
    var recording: ECGRecording
}

nonisolated extension LoadedRecording {
    /// Reads a CSV file. Files picked in the Files app need security-scoped access.
    static func read(from url: URL, device: RecordingDevice) throws -> LoadedRecording {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        let text: String
        do {
            text = try String(contentsOf: url, encoding: .utf8)
        } catch {
            var encoding = String.Encoding.utf8
            do {
                text = try String(contentsOf: url, usedEncoding: &encoding)
            } catch {
                throw ECGSourceError.unreadableFile(String(localized: "\(url.lastPathComponent) couldn't be read as text."))
            }
        }
        let name = url.lastPathComponent
        if let export = try VestExport.decode(text: text, name: url.deletingPathExtension().lastPathComponent) {
            return LoadedRecording(name: name, recording: export.makeRecording(device: device))
        }
        return LoadedRecording(name: name, recording: try ECGCSVParser.parse(text, name: name, device: device))
    }
}

/// Plays back a file as if the device had just sent it. No status and no recording control,
/// so it shows the path for a device that only delivers finished recordings.
final class FileECGSource: ECGSource {
    let device: RecordingDevice
    private let file: LoadedRecording?

    init(device: RecordingDevice, file: LoadedRecording?) {
        self.device = device
        self.file = file
    }

    func prepare() async throws {
        guard file != nil else { throw ECGSourceError.noFileChosen }
    }

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        guard var recording = file?.recording else { return nil }
        recording.id = UUID()
        recording.device = device
        recording.startDate = .now
        return recording
    }
}

/// Recordings bundled with the app, so a file can be tried without the Files app.
nonisolated enum SampleRecording: String, CaseIterable, Identifiable, Sendable {
    case normal = "sample-normal"
    case looseElectrode = "sample-loose"
    case irregular = "sample-irregular"

    var id: Self { self }

    var title: String {
        switch self {
        case .normal: String(localized: "Sample: normal rhythm")
        case .looseElectrode: String(localized: "Sample: electrode 2 loose")
        case .irregular: String(localized: "Sample: fast, irregular rhythm")
        }
    }

    func url(in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: rawValue, withExtension: "csv")
    }

    func load(as device: RecordingDevice, bundle: Bundle = .main) throws -> LoadedRecording {
        guard let url = url(in: bundle) else {
            throw ECGSourceError.unreadableFile(String(localized: "\(rawValue).csv isn't in the app."))
        }
        return try LoadedRecording.read(from: url, device: device)
    }
}

nonisolated extension VestExport {
    func makeRecording(device: RecordingDevice, startDate: Date = .now) -> ECGRecording {
        let stored = channels.compactMap { channel -> ECGChannel? in
            guard let lead = ECGLead(rawValue: channel.lead) else { return nil }
            return ECGChannel(lead: lead, waveform: Waveform(samples: channel.samples, sampleRate: sampleRate))
        }
        return ECGRecording(
            device: device,
            deviceModel: deviceModel,
            startDate: startDate,
            channels: stored,
            origin: .imported
        )
    }
}
