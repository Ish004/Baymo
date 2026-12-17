import SwiftUI

nonisolated enum CheckRowState {
    case waiting, checking, passed, failed
}

/// The three signal-check rows shared by the vest and Apple Watch checks.
struct SignalCheckRows: View {
    let device: RecordingDevice
    var stage: CheckStage = .live
    var layers: [SignalLayer] = SignalLayer.allCases
    let states: [SignalLayer: CheckRowState]
    var waitingNote: LocalizedStringKey?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(layers) { layer in
                row(layer)
                if layer == .received, states[layer] == .checking, let waitingNote {
                    Text(waitingNote)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 46)
                        .padding(.bottom, 10)
                }
                if layer != layers.last {
                    Divider()
                }
            }
        }
        .card()
    }

    private func row(_ layer: SignalLayer) -> some View {
        let state = states[layer] ?? .waiting
        return HStack(spacing: 14) {
            Group {
                switch state {
                case .waiting:
                    Image(systemName: "circle.dashed").foregroundStyle(.secondary)
                case .checking:
                    ProgressView()
                case .passed:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed:
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.orange)
                }
            }
            .font(.title2)
            .frame(width: 32)
            Text(layer.title(for: device, stage: stage)).font(.headline)
            Spacer()
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(layer.title(for: device, stage: stage))
        .accessibilityValue(accessibilityValue(for: state))
    }

    private func accessibilityValue(for state: CheckRowState) -> Text {
        switch state {
        case .waiting: Text("Waiting")
        case .checking: Text("Checking")
        case .passed: Text("Passed")
        case .failed: Text("Problem found")
        }
    }
}

/// What went wrong and how to fix it. The "Check again" action lives in the screen's action bar.
struct SignalProblemCard<Extra: View>: View {
    let problem: SignalProblem
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(problem.reason, systemImage: "exclamationmark.bubble.fill")
                .font(.headline)
            extra
                .frame(maxWidth: .infinity)
            Text(problem.fix)
        }
        .card()
    }
}

extension SignalProblemCard where Extra == EmptyView {
    init(problem: SignalProblem) {
        self.init(problem: problem) { EmptyView() }
    }
}

/// The "Check again" action shared by the vest and Apple Watch checks.
struct CheckAgainButton: View {
    var title: LocalizedStringKey = "Check again"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .wideProminentButton()
        .accessibilityIdentifier("signal.checkAgain")
    }
}
