import Foundation
import Network
import Observation

/// Serial, bounded framing over TCP. No patient profile, baseline or notes cross this connection.
@MainActor
final class VestTransport {
    private let connection: NWConnection
    private var decoder = VestFrameDecoder()
    private var closed = false
    var onMessage: ((VestMessage) -> Void)?
    var onReady: (() -> Void)?
    var onClose: ((String) -> Void)?

    init(_ connection: NWConnection) { self.connection = connection }
    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self, !self.closed else { return }
                switch state {
                case .ready: self.onReady?(); self.receive()
                case .failed(let error): self.close(reason: error.localizedDescription)
                case .cancelled: self.close(reason: "Simulator connection closed.")
                case .waiting(let error): self.close(reason: error.localizedDescription)
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }
    func send(_ message: VestMessage) async throws {
        guard !closed else { throw VestLinkError.disconnected }
        let data = try VestFrameDecoder.encode(message)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            })
        }
    }
    func close(reason: String = "Simulator disconnected.") {
        guard !closed else { return }
        closed = true
        connection.stateUpdateHandler = nil
        connection.cancel()
        onClose?(reason)
        onMessage = nil; onReady = nil; onClose = nil
    }
    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] bytes, _, complete, error in
            Task { @MainActor [weak self] in
                guard let self, !self.closed else { return }
                do {
                    if let bytes {
                        for message in try self.decoder.append(bytes) { self.onMessage?(message) }
                    }
                } catch { self.close(reason: error.localizedDescription); return }
                if let error { self.close(reason: error.localizedDescription) }
                else if complete { self.close() }
                else { self.receive() }
            }
        }
    }
}

@MainActor @Observable
final class VestDiscovery {
    struct Peer: Identifiable {
        let id: String
        let name: String
        let endpoint: NWEndpoint
    }
    private(set) var peers: [Peer] = []
    private(set) var error: String?
    @ObservationIgnored private var browser: NWBrowser?
    func start() {
        guard browser == nil else { return }
        error = nil
        let browser = NWBrowser(for: .bonjour(type: VestProtocol.serviceType, domain: nil), using: .tcp)
        self.browser = browser
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor [weak self] in
                self?.peers = results.compactMap { result in
                    guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                    return Peer(id: String(describing: result.endpoint), name: name, endpoint: result.endpoint)
                }.sorted { $0.name < $1.name }
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                switch state {
                case .failed(let error), .waiting(let error): self?.error = error.localizedDescription
                default: break
                }
            }
        }
        browser.start(queue: .main)
    }
    func stop() { browser?.cancel(); browser = nil; peers = [] }
}
