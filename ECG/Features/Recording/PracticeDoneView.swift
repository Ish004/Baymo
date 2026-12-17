import SwiftUI

/// End of the practice recording at the first visit. Nothing was saved.
struct PracticeDoneView: View {
    @Environment(DemoStore.self) private var store
    @Environment(RecordingFlow.self) private var flow

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(.green)
                    .padding(.top, 40)
                Text("Practice done")
                    .font(.largeTitle.bold())
                Text("That's how a recording works. From the next one, \(store.child.firstName)'s recordings are compared with the hospital recording and saved for the doctor.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .flowToolbar(.none, hidesBackButton: true)
        .actionBar {
            Button {
                flow.close()
                flow.onPracticeDone()
            } label: {
                Text("Continue").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("practice.done")
        }
    }
}
