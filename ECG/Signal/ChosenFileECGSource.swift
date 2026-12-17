import Foundation

/// A CSV file the parent picked in Files, standing in for a device that only delivers finished
/// recordings. The file is read when the attempt prepares, off the main thread.
final class ChosenFileECGSource: ECGFileChoosing {
    let device = RecordingDevice.otherDevice

    /// Bigger than a long recording ever is, so a wrong file fails fast instead of exhausting memory.
    nonisolated static let maximumFileSize = 50_000_000

    var chosenFile: URL? {
        didSet { loaded = nil }
    }
    private var loaded: LoadedRecording?

    init(file: URL? = nil) {
        chosenFile = file
    }

    /// Test seam: called on whatever thread reads the file.
    var onRead: (@Sendable () -> Void)?

    func prepare() async throws {
        // A different file may be chosen while one is being read: read the newest.
        while true {
            guard let url = chosenFile else { throw ECGSourceError.noFileChosen }
            let result = try await Self.read(url, device: device, onRead: onRead)
            if chosenFile == url {
                loaded = result
                return
            }
        }
    }

    func nextRecording(after date: Date, timeout: Duration) async throws -> ECGRecording? {
        guard var recording = loaded?.recording else { return nil }
        recording.id = UUID()
        return recording
    }

    /// A 5-minute file has about 150,000 rows, so it never parses on the main actor.
    @concurrent private static func read(
        _ url: URL, device: RecordingDevice, onRead: (@Sendable () -> Void)?
    ) async throws -> LoadedRecording {
        onRead?()
        do {
            try checkSize(of: url)
            return try LoadedRecording.read(from: url, device: device)
        } catch let error as ECGSourceError {
            throw error
        } catch {
            throw ECGSourceError.unreadableFile(error.localizedDescription)
        }
    }

    /// Picked files need security-scoped access to be inspected too.
    private nonisolated static func checkSize(of url: URL) throws {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maximumFileSize {
            throw ECGSourceError.unreadableFile(String(localized: "This file is too large to be one recording."))
        }
    }
}
