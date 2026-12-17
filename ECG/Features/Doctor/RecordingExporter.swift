import SwiftData
import SwiftUI
import UIKit

/// Puts recordings into files the doctor can share. The store is read on the main actor;
/// building the CSV text, writing files and zipping run in a detached task.
@MainActor
enum RecordingExporter {
    /// One recording as a CSV file in the export folder. The signal is the one the recording screen already shows.
    static func exportOne(_ entry: RecordingEntry, store: DemoStore) async throws -> URL {
        guard let recording = store.recording(for: entry.id) else { throw ExportError.noSignal }
        return try await Task.detached(priority: .userInitiated) { try ExportWork.one(entry, recording: recording) }.value
    }

    /// A zip of every recording. Only the entries are read here; the signals are read from the database
    /// one at a time in the background, so they are neither decoded on the main actor nor kept afterwards.
    static func exportAll(store: DemoStore) async throws -> URL {
        let entries = store.recordings
        let container = store.modelContainer
        return try await Task.detached(priority: .userInitiated) { try ExportWork.all(entries, container: container) }.value
    }

    enum ExportError: LocalizedError {
        case noSignal
        case zipFailed

        var errorDescription: String? {
            switch self {
            case .noSignal: String(localized: "This recording has no signal.")
            case .zipFailed: String(localized: "The zip file could not be made.")
            }
        }
    }
}

nonisolated enum ExportWork {
    /// Every export lives here; the previous one is cleared before a new one is written.
    static func freshExportFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ECG Export", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func one(_ entry: RecordingEntry, recording: ECGRecording) throws -> URL {
        let folder = try freshExportFolder()
        let url = folder.appendingPathComponent(ECGCSVWriter.fileName(for: entry))
        try ECGCSVWriter.csv(for: recording, entry: entry).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// `recordings.csv` and one CSV per recording that has a signal, written to `folder`.
    /// Each signal is read from `container`, written and released before the next one.
    static func writeFolder(_ entries: [RecordingEntry], container: ModelContainer, to folder: URL) throws -> [URL] {
        var urls: [URL] = []
        var rows: [ECGCSVWriter.IndexRow] = []
        for entry in entries {
            try autoreleasepool {
                let recording = try ECGDatabase.recording(for: entry.id, in: container)
                let name = ECGCSVWriter.fileName(for: entry)
                if let recording {
                    let url = folder.appendingPathComponent(name)
                    try ECGCSVWriter.csv(for: recording, entry: entry).write(to: url, atomically: true, encoding: .utf8)
                    urls.append(url)
                }
                rows.append(ECGCSVWriter.IndexRow(entry: entry, recording: recording, file: recording == nil ? "" : name))
            }
        }
        let indexURL = folder.appendingPathComponent("recordings.csv")
        try ECGCSVWriter.index(rows).write(to: indexURL, atomically: true, encoding: .utf8)
        return [indexURL] + urls
    }

    static func all(_ entries: [RecordingEntry], container: ModelContainer) throws -> URL {
        let parent = try freshExportFolder()
        let folder = parent.appendingPathComponent("ECG recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Only the zip is kept.
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try writeFolder(entries, container: container, to: folder)

        var coordinationError: NSError?
        var result: Result<URL, Error>?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinationError) { zipped in
            do {
                // The coordinated copy is removed when this block returns, so copy it out.
                let destination = parent.appendingPathComponent("ECG recordings.zip")
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.copyItem(at: zipped, to: destination)
                result = .success(destination)
            } catch {
                result = .failure(error)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw RecordingExporter.ExportError.zipFailed }
        return try result.get()
    }
}

/// A prepared file, shown in the share sheet.
struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension View {
    /// Presents the share sheet for a prepared file and an alert when preparing failed.
    func exportPresentation(file: Binding<SharedFile?>, failure: Binding<String?>) -> some View {
        sheet(item: file) { file in
            ShareSheet(url: file.url)
                .presentationDetents([.medium, .large])
        }
        .alert(
            "Export failed",
            isPresented: Binding(get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Couldn't export: \(failure.wrappedValue ?? "")")
        }
    }
}
