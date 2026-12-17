import SwiftUI

/// Vest preparation is the first recording screen. CSV import remains available in settings.
struct GetReadyView: View {
    @Environment(DemoStore.self) private var store
    @Environment(RecordingFlow.self) private var flow
    @State private var isPickingFile = false

    var body: some View {
        Group {
            if store.chosenDevice == .vest {
                if flow.source != nil {
                    SessionView(total: store.recordingSeconds)
                } else {
                    ProgressView().task { flow.configure(with: .vest, store: store) }
                }
            } else {
                ScrollView {
                    VStack(spacing: 24) {
                        Image(systemName: store.chosenDevice.symbol).font(.largeTitle).foregroundStyle(.tint)
                        Text(store.chosenDevice == .otherDevice ? "Import an ECG file" : "Apple Watch").font(.title2.bold())
                        Text("Record on your device, then import the recording for review.")
                            .foregroundStyle(.secondary)
                    }.padding(24)
                }
                .background { BaymoClinicalBackground() }
                .navigationTitle("ECG Recording").navigationBarTitleDisplayMode(.inline)
                .flowToolbar()
                .actionBar {
                    Button {
                        if store.chosenDevice == .otherDevice {
                            if let url = store.sampleToPick?.url() {
                                flow.start(with: .otherDevice, store: store, guided: false, file: url)
                            } else { isPickingFile = true }
                        }
                        else { flow.start(with: store.chosenDevice, store: store, guided: true) }
                    } label: {
                        Text(store.chosenDevice == .otherDevice ? "Choose file" : "Continue").frame(maxWidth: .infinity)
                    }.wideProminentButton().accessibilityIdentifier("flow.chooseFile")
                }
                .csvFilePicker(isPresented: $isPickingFile) { url in
                    flow.start(with: .otherDevice, store: store, guided: false, file: url)
                }
            }
        }
    }
}
