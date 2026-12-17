import SwiftUI

/// Shown above app content while changes have not reached persistent storage.
struct StorageProblemBanner: View {
    @Environment(DemoStore.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Saving isn't working", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text("Your latest changes are only in this session. Keep the phone unlocked and try saving again before closing the app.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try Saving Again") { store.retrySaving() }
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("storage.problem")
    }
}

struct StorageRecoveryView: View {
    @Environment(DemoStore.self) private var store
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "externaldrive.badge.exclamationmark").font(.system(size: 48)).foregroundStyle(.tint)
            Text("Your saved data is unavailable").font(.title2.bold())
            Text("Unlock the phone and try again. Your existing data has not been replaced.")
                .foregroundStyle(.secondary)
            Button("Try Again") { store.retryOpeningStorage() }.wideProminentButton()
        }
        .multilineTextAlignment(.center).padding(28).screenBackground()
    }
}

#Preview {
    StorageProblemBanner()
        .padding()
        .screenBackground()
}
