import LocalAuthentication
import SwiftUI

@MainActor
enum LocalDataDeletion {
    static func perform(in store: DemoStore) async throws {
        let context = LAContext()
        var error: NSError?
        var usesTestStorage = false
        #if DEBUG
        usesTestStorage = store.isUITesting
        #endif
        // iOS owns the passcode/biometric screen. Phones without a passcode still
        // require the explicit destructive confirmation shown by the caller.
        if !usesTestStorage && context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            guard try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Confirm deleting Baymo data from this iPhone.") else { return }
        }
        let childName = store.child.firstName
        store.deleteAllLocalData()
        store.deletedChildName = childName
        if store.storageProblem != .couldNotSave { store.showsDataDeleted = true }
    }
}

struct DataDeletedView: View {
    @Environment(DemoStore.self) private var store
    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 24)
            BaymoIllustration(name: "MotherProfile", height: 146)
                .frame(width: 230, height: 230)
                .background(Color.baymoSurface.opacity(0.45), in: .circle)
            Text("\(store.deletedChildName)'s data is deleted").font(.title.bold()).foregroundStyle(.tint)
                .accessibilityIdentifier("data.deletedTitle")
            Text("To set up again, you'll need a code from your child's doctor.")
                .font(.body).foregroundStyle(.secondary)
            Spacer(minLength: 24)
            Spacer(minLength: 0)
            Button { store.showsDataDeleted = false; store.deletedChildName = "" } label: { Text("Done").frame(maxWidth: .infinity) }
                .wideProminentButton().accessibilityIdentifier("data.deletedDone")
        }.multilineTextAlignment(.center).padding(.horizontal, 22).padding(.bottom, 12)
            .background(Color.baymoBackground.ignoresSafeArea())
    }
}
