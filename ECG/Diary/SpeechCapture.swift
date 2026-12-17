import AVFoundation
import Foundation
import Observation
import Speech

/// Turns what the parent says into text, on the phone, with `SpeechAnalyzer` and `SpeechTranscriber`.
/// The sound is never kept: each microphone buffer goes straight to the transcriber and is dropped.
@Observable
@MainActor
final class SpeechCapture {
    enum Failure: Error, Equatable {
        /// The parent turned the microphone off for the app.
        case microphoneOff
        /// No English transcriber or model, or no microphone input.
        case unavailable
    }

    /// Skips the microphone and hears `DiaryParsers.sampleVoiceNote`. Set before `checkAvailability()`.
    var sampleMode = false
    var sampleText = DiaryParsers.sampleVoiceNote
    /// Whether the microphone shows, and what a tap does. Hidden until checked.
    private(set) var availability: VoiceAvailability = .unavailable
    /// 0 to 1 while the English speech model downloads, else nil.
    private(set) var downloadProgress: Double?
    /// Set when the last download didn't finish.
    private(set) var downloadFailed = false
    /// What has been heard so far.
    private(set) var liveText = ""

    /// How long the sample voice note takes to "say".
    private static let sampleDuration = Duration.seconds(1)
    /// How long Stop waits for the last words before giving up on them.
    private static let finishingLimit = Duration.seconds(5)

    private var finishedText = ""
    private var volatileText = ""
    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var buffers: AsyncStream<AVReadOnlyAudioPCMBuffer>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var sampleTask: Task<Void, Never>?
    /// Bumped by `cancel()`. A start that was cancelled while it waited stops at its next step and leaves the new one alone.
    private var generation = 0

    func checkAvailability() async {
        availability = await VoiceAvailability.current(sampleMode: sampleMode)
    }

    /// Downloads the English speech model, showing progress. A failed download leaves the button to try again.
    func download() async {
        guard downloadProgress == nil else { return }
        downloadFailed = false
        downloadProgress = 0
        defer { downloadProgress = nil }
        do {
            guard let locale = await VoiceAvailability.transcriptionLocale() else {
                availability = .unavailable
                return
            }
            try await install(SpeechTranscriber(locale: locale, preset: .progressiveTranscription))
        } catch {
            downloadFailed = true
        }
        await checkAvailability()
        // The system may finish the download later on its own.
        if availability == .needsDownload { downloadFailed = true }
    }

    /// Starts listening. Throws `.microphoneOff` when the parent turned the microphone off, else `.unavailable`.
    func start() async throws {
        cancel()
        let current = generation
        finishedText = ""
        volatileText = ""
        liveText = ""
        if sampleMode {
            startSample()
            return
        }
        guard await Self.microphoneAllowed() else { throw Failure.microphoneOff }
        do {
            try isCurrent(current)
            try await listen(current)
        } catch {
            if current == generation { cancel() }
            throw Failure.unavailable
        }
    }

    /// Stops listening and returns everything heard.
    func stop() async -> String {
        if sampleMode {
            await sampleTask?.value
            sampleTask = nil
            liveText = sampleText
            return sampleText
        }
        // Ending the buffers ends the transcriber's input once the last ones are converted.
        stopAudio()
        if let analyzer {
            let deadline = Task {
                do { try await Task.sleep(for: Self.finishingLimit) } catch { return }
                await analyzer.cancelAndFinishNow()
            }
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
            await resultsTask?.value
            deadline.cancel()
        }
        analyzer = nil
        resultsTask = nil
        return (finishedText + volatileText).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Stops listening and drops what was heard. Safe to call at any time.
    func cancel() {
        generation += 1
        sampleTask?.cancel()
        sampleTask = nil
        stopAudio()
        if let analyzer {
            Task { await analyzer.cancelAndFinishNow() }
        }
        analyzer = nil
        resultsTask?.cancel()
        resultsTask = nil
    }

    // MARK: - Listening

    /// Each step after a wait first checks that this start is still `current`, so state is only set by the latest one.
    private func listen(_ current: Int) async throws {
        guard let locale = await VoiceAvailability.transcriptionLocale() else { throw Failure.unavailable }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        do {
            // Normally done already from the button; the system may have removed the model since.
            defer { downloadProgress = nil }
            try await install(transcriber)
        }
        try isCurrent(current)

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let engine = AVAudioEngine()
        self.engine = engine
        // Without a microphone (a Mac or Simulator without one) the formats are empty, and a tap on them would crash.
        let hardwareFormat = engine.inputNode.inputFormat(forBus: 0)
        let micFormat = engine.inputNode.outputFormat(forBus: 0)
        guard hardwareFormat.sampleRate > 0, hardwareFormat.channelCount > 0,
              micFormat.sampleRate > 0, micFormat.channelCount > 0,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber], considering: micFormat)
        else { throw Failure.unavailable }
        try isCurrent(current)

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    self?.take(result, from: current)
                }
            } catch {
                // The analysis ended early. Stop returns what was heard before.
            }
        }
        try await analyzer.prepareToAnalyze(in: format)
        try isCurrent(current)

        let (inputs, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let (buffers, bufferInput) = AsyncStream.makeStream(of: AVReadOnlyAudioPCMBuffer.self)
        self.buffers = bufferInput
        Task { await Self.feed(buffers, as: format, into: input) }
        try await analyzer.start(inputSequence: inputs)
        try isCurrent(current)

        try Self.tap(engine.inputNode, format: micFormat, into: bufferInput)
        engine.prepare()
        try engine.start()
    }

    private func isCurrent(_ current: Int) throws {
        if current != generation { throw CancellationError() }
    }

    /// Adds a result to what was heard, unless it comes from a session that was cancelled since.
    private func take(_ result: SpeechTranscriber.Result, from current: Int) {
        guard current == generation else { return }
        let text = String(result.text.characters)
        if result.isFinal {
            finishedText += text
            volatileText = ""
        } else {
            volatileText = text
        }
        liveText = (finishedText + volatileText).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func stopAudio() {
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        engine = nil
        buffers?.finish()
        buffers = nil
    }

    /// Downloads the transcriber's model if it isn't on the phone, reporting progress. The caller clears the progress.
    private func install(_ transcriber: SpeechTranscriber) async throws {
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) else { return }
        let progress = request.progress
        let watcher = Task { [weak self] in
            while !Task.isCancelled {
                self?.downloadProgress = progress.fractionCompleted
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        defer { watcher.cancel() }
        try await request.downloadAndInstall()
    }

    private static func microphoneAllowed() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: true
        case .undetermined: await AVAudioApplication.requestRecordPermission()
        default: false
        }
    }

    /// Hands each microphone buffer on as it comes, from the audio thread. Nothing else happens there.
    private nonisolated static func tap(
        _ node: AVAudioInputNode,
        format: AVAudioFormat,
        into buffers: AsyncStream<AVReadOnlyAudioPCMBuffer>.Continuation
    ) throws {
        try node.installAudioTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            buffers.yield(buffer)
        }
    }

    /// Converts the microphone's buffers to the transcriber's format, off the main thread, and ends the input with them.
    @concurrent
    private nonisolated static func feed(
        _ buffers: AsyncStream<AVReadOnlyAudioPCMBuffer>,
        as format: AVAudioFormat,
        into input: AsyncStream<AnalyzerInput>.Continuation
    ) async {
        let converter = AnalyzerInputConverter(analyzerFormat: format)
        do {
            for await buffer in buffers {
                for converted in try converter.convert(AVAudioPCMBuffer(copying: buffer), at: nil) {
                    input.yield(converted)
                }
            }
            for converted in try converter.flush() {
                input.yield(converted)
            }
        } catch {
            // A buffer that can't be converted ends the input. Stop returns what was heard before.
        }
        input.finish()
    }

    // MARK: - Sample voice note

    /// "Says" the sample note a word at a time, so the sheet looks as it does with the microphone.
    private func startSample() {
        let note = sampleText
        let words = note.split(separator: " ")
        let step = Self.sampleDuration / words.count
        sampleTask = Task { [weak self] in
            for count in words.indices {
                do { try await Task.sleep(for: step) } catch { return }
                self?.liveText = words[...count].joined(separator: " ")
            }
        }
    }
}
