import SwiftUI

/// Live Bluetooth readout for the connected vest. Opened from the Facilitator panel while vest debug is on.
struct VestDebugView: View {
    @Environment(DemoStore.self) private var store
    @State private var paper: [PaperLead] = []
    @State private var filterTask: Task<Void, Never>?
    @State private var filterAgain = false

    private var vest: BluetoothVestSource { store.bluetoothVest }
    private var feed: VestDebugFeed { vest.vestDebug }

    var body: some View {
        VStack(spacing: 0) {
            livePaper
            List {
            Section("Connection") {
                LabeledContent("Link", value: vest.debugLinkTitle)
                LabeledContent("Name", value: vest.peerName)
                LabeledContent("State", value: vest.isReady ? "Connected" : vest.isScanning ? "Scanning" : "Idle")
                LabeledContent("Status", value: vest.statusMessage)
                LabeledContent("RSSI", value: vest.debugRSSI.map { "\($0)" } ?? "—")
            }
            Section("Battery") {
                LabeledContent("Raw byte", value: feed.lastBatteryByte.map(String.init) ?? "—")
                LabeledContent("Shown", value: vest.batteryPercent.map { "\($0)%" } ?? "Hidden")
            }
            Section("Stream") {
                LabeledContent("Packets", value: "\(feed.packetCount)")
                LabeledContent("Bytes", value: "\(feed.byteCount)")
                LabeledContent("Decoded frames", value: "\(feed.decodedFrames)")
                LabeledContent("Packets per second", value: String(format: "%.1f", feed.packetsPerSecond))
                LabeledContent("Last packet", value: feed.lastPacketAt?.formatted(date: .omitted, time: .standard) ?? "—")
            }
            Section("Latest waveform") {
                LabeledContent("Length", value: feed.lastPacketLength == 0 ? "—" : "\(feed.lastPacketLength) bytes")
                LabeledContent("Decoder", value: feed.packetCount == 0 ? "—" : feed.lastPacketAccepted ? "Accepted" : "Ignored")
                Text(feed.lastCounts.isEmpty ? "No counts yet." : feed.lastCounts.map(String.init).joined(separator: "  "))
                    .font(.body.monospaced())
                    .textSelection(.enabled)
            }
            Section("Notifies") {
                if feed.lines.isEmpty {
                    Text(vest.isReady ? "Waiting for the vest." : "No notifies yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(feed.lines) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(line.time.formatted(date: .omitted, time: .standard))  \(line.kind)  \(line.byteCount) bytes")
                                .font(.caption)
                            Text(line.summary)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            }
        }
        .navigationTitle("Vest debug")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("vest.debug")
        .onAppear { schedulePaper() }
        .onChange(of: feed.live.token) { _, _ in schedulePaper() }
        .onDisappear {
            filterTask?.cancel()
            filterTask = nil
            filterAgain = false
        }
    }

    /// The last 10 seconds, pinned to the newest sample. Belt counts are filtered off the main actor.
    private var livePaper: some View {
        VStack(alignment: .leading, spacing: 6) {
            if paper.isEmpty {
                ContentUnavailableView("No waveform yet", systemImage: "waveform.path.ecg", description: Text(vest.isReady ? "Waiting for the vest." : "No notifies yet."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ECGPaperStrip(leads: paper, showsPulse: false, zoomable: false, followsTrailing: true, revision: feed.live.token)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(.rect(cornerRadius: 16))
            }
            Text("Last 10 seconds · 25 mm/s · 10 mm/mV")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(height: 380)
    }

    /// At most a few filters a second. Packets that arrive during a filter are drawn on the next one.
    private func schedulePaper() {
        if filterTask != nil {
            filterAgain = true
            return
        }
        let snapshot = vest.vestDebug.live
        filterTask = Task {
            let leads = await Task.detached(priority: .userInitiated) {
                VestDebugPaper.leads(from: snapshot)
            }.value
            guard !Task.isCancelled else {
                filterTask = nil
                return
            }
            paper = leads
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else {
                filterTask = nil
                return
            }
            filterTask = nil
            if filterAgain {
                filterAgain = false
                schedulePaper()
            }
        }
    }
}
