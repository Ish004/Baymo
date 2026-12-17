import SwiftUI

/// The countdown for a device the app starts but that doesn't report its status.
/// A vest that reports its status records on the session screen instead.
struct RecordView: View {
    @Environment(DemoStore.self) private var store
    @Environment(RecordingFlow.self) private var flow

    @State private var elapsed = 0
    @State private var breathe = false
    /// Why the recording couldn't start. The countdown doesn't run then.
    @State private var startError: (any Error)?

    private var total: Int { store.recordingSeconds }
    private var remaining: Int { max(total - elapsed, 0) }
    private var progress: Double { total == 0 ? 0 : Double(elapsed) / Double(total) }
    private var remainingText: String {
        Duration.seconds(remaining).formatted(.time(pattern: .minuteSecond))
    }

    var body: some View {
        ScrollView {
            if let startError {
                startFailed(startError)
            } else {
                recordingStatus
            }
        }
        .screenBackground()
        .navigationTitle("Recording")
        .navigationBarTitleDisplayMode(.inline)
        .flowToolbar(.stopRecording, hidesBackButton: true)
        .task { await record() }
        .onAppear {
            withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) {
                breathe = true
            }
        }
    }

    private var recordingStatus: some View {
        VStack(spacing: 28) {
            countdown
                .padding(.top, 24)
            HStack(spacing: 8) {
                Circle()
                    .fill(.green)
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                Text("Recording — keep still")
            }
            .font(.headline)
            Text("Talking softly or reading a quiet story can help \(store.child.firstName) stay calm.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity)
    }

    private func startFailed(_ error: any Error) -> some View {
        VStack(spacing: 20) {
            SignalProblemCard(problem: SignalLayer.received
                .problem(for: flow.device, stage: .live, childName: store.child.firstName, electrodes: [])
                .explaining(error))
            Button {
                flow.path.removeLast()
            } label: {
                Text("Go back").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
        }
        .padding()
    }

    private var countdown: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: 14)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(.tint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: elapsed)
            // A slow "breathe" circle gives the child something calm to watch.
            Circle()
                .fill(.tint.opacity(0.12))
                .padding(32)
                .scaleEffect(breathe ? 1 : 0.8)
            VStack(spacing: 4) {
                Text(remainingText)
                    .font(.system(size: 56, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                Text("left")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 260, height: 260)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Time left")
        .accessibilityValue(remainingText)
    }

    private func record() async {
        guard let control = flow.source as? any ECGRecordingControl else { return }
        do {
            // Idempotent: the source may already be prepared.
            try await control.prepare()
            try await control.startRecording(duration: .seconds(total))
        } catch {
            if !Task.isCancelled { startError = error }
            return
        }
        while elapsed < total {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            withAnimation { elapsed += 1 }
        }
        // The device now sends its recording; the check screen fetches and checks it.
        guard !Task.isCancelled, flow.path.last == .record else { return }
        flow.path.removeLast()
        flow.path.append(.check)
    }
}
