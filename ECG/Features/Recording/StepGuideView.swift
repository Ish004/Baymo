import SwiftUI

/// Shows device instructions one step at a time. Parents can tap Next/Back or swipe.
struct StepGuideView: View {
    let title: LocalizedStringKey
    let steps: [GuideStep]
    let finishTitle: LocalizedStringKey
    let onFinish: () -> Void

    @State private var index = 0

    private var isLastStep: Bool { index == steps.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Text("Step \(index + 1) of \(steps.count)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(index + 1), total: Double(steps.count))
                    .accessibilityHidden(true)
            }
            .padding([.horizontal, .top])
            TabView(selection: $index) {
                ForEach(steps.indices, id: \.self) { stepIndex in
                    ScrollView {
                        page(steps[stepIndex])
                    }
                    .tag(stepIndex)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .screenBackground()
        .actionBar {
            HStack(spacing: 12) {
                if index > 0 {
                    Button {
                        withAnimation { index -= 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .accessibilityLabel("Back")
                }
                Button {
                    if isLastStep {
                        onFinish()
                    } else {
                        withAnimation { index += 1 }
                    }
                } label: {
                    (isLastStep ? Text(finishTitle) : Text("Next"))
                        .frame(maxWidth: .infinity)
                }
                .wideProminentButton()
                .accessibilityIdentifier(isLastStep ? "guide.finish" : "guide.next")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .flowToolbar()
    }

    private func page(_ step: GuideStep) -> some View {
        VStack(spacing: 20) {
            RoundedRectangle(cornerRadius: 24)
                .fill(Color.baymoCard)
                .frame(height: 220)
                .overlay {
                    VStack(spacing: 10) {
                        Image(systemName: step.symbol)
                            .font(.system(size: 80))
                            .foregroundStyle(.tint)
                        Text("Picture coming soon")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .accessibilityHidden(true)
            Text(step.title)
                .font(.title2.bold())
            Text(step.detail)
                .font(.title3)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding()
    }
}
