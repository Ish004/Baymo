import SwiftUI
import CoreBluetooth

struct BluetoothConnectionView: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var onContinue: (() -> Void)? = nil
    var onSkip: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var rejectedVests: Set<UUID> = []
    @State private var selectedVest: BluetoothVestSource.NearbyVest?
    @State private var requestedSearch = false
    @State private var showsBluetoothHelp = false

    private var vest: BluetoothVestSource { store.bluetoothVest }
    private var denied: Bool { vest.radioState == .unauthorized }
    private var poweredOff: Bool { vest.radioState == .poweredOff }
    private var unavailable: Bool { vest.radioState == .unsupported }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    illustration(availableHeight: geometry.size.height)
                        .padding(.top, vest.isScanning || vest.isConnecting ? 60 : vest.isReady ? 0 : 24)
                    if vest.isReady || denied || poweredOff || unavailable || (!requestedSearch && !vest.isScanning && !vest.isConnecting) {
                        VStack(spacing: 10) {
                            Text(title).font(.title.bold()).foregroundStyle(.tint)
                                .accessibilityIdentifier("bluetooth.title")
                            Text(detail).font(.body).foregroundStyle(.secondary)
                                .frame(maxWidth: vest.isReady ? 320 : .infinity)
                        }.frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    }
                    if vest.isReady {
                        if let battery = vest.batteryPercent {
                            let low = battery <= 20
                            Label("\(battery)%", systemImage: "battery.100")
                                .font(.body)
                                .foregroundStyle(low ? Color.baymoAttention : .secondary)
                                .frame(maxWidth: .infinity)
                                .accessibilityLabel("Vest battery \(battery) percent")
                                .accessibilityIdentifier("bluetooth.battery")
                        }
                        if onContinue == nil {
                            Button("Disconnect", role: .destructive) { vest.disconnect() }
                                .accessibilityIdentifier("bluetooth.disconnect").frame(maxWidth: .infinity)
                        }
                    } else if poweredOff {
                        Button("How to Turn On Bluetooth") { showsBluetoothHelp = true }
                            .frame(maxWidth: .infinity)
                    } else if !denied && !unavailable && (requestedSearch || vest.isScanning || vest.isConnecting) {
                        VStack(alignment: .leading, spacing: 20) {
                            Text(vest.isScanning ? "Searching for your vest…" : vest.statusMessage)
                                .font(.subheadline).foregroundStyle(.secondary)
                            BaymoInstructionSteps(steps: [
                                ("1. Switch the vest on", "Make sure your ECG vest is powered on."),
                                ("2. Keep your phone nearby", "Place your phone next to the vest for a better connection.")
                            ])
                        }.padding(20).background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                            .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
                    }
                }
                .frame(maxWidth: 500, alignment: .leading).frame(maxWidth: .infinity)
                .padding(24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { BaymoClinicalBackground(showsWave: !vest.isScanning && !vest.isConnecting) }
        .navigationBarTitleDisplayMode(.inline)
        .actionBar { actions }
        .sheet(item: $selectedVest, onDismiss: {
            if poweredOff { showsBluetoothHelp = true } else { presentNextVest() }
        }) { item in
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 6) {
                        Text("Vest Found").font(.title2.bold())
                        Text("We found a nearby device. Is this your ECG vest?")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    Image("VestFound").resizable().scaledToFit().frame(width: 120, height: 136).accessibilityHidden(true)
                    Text(item.name).font(.headline)
                    Button {
                        vest.connect(item.id)
                        store.preferences.vestLink = .bluetooth
                        store.preferences.externalSimulatorEnabled = false
                        store.preferredDevice = .vest
                        selectedVest = nil
                    } label: { Text("Connect").frame(maxWidth: .infinity) }
                        .wideProminentButton().accessibilityIdentifier("bluetooth.confirmConnect")
                    Button { rejectedVests.insert(item.id); selectedVest = nil } label: { Text("Not My Vest").frame(maxWidth: .infinity) }.wideButton()
                }
                .padding(24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .interactiveDismissDisabled()
            .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(440), .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsBluetoothHelp) { bluetoothHelp }
        .onChange(of: vest.radioState, initial: true) { _, state in
            if state != .poweredOn && state != .unknown && state != .resetting {
                if selectedVest != nil { selectedVest = nil }
                else if state == .poweredOff { showsBluetoothHelp = true }
            }
            if state == .poweredOn && (showsBluetoothHelp || requestedSearch) {
                showsBluetoothHelp = false
                requestedSearch = true
                if !vest.isScanning { vest.startScan() }
            }
        }
        .onChange(of: vest.nearby, initial: true) { _, _ in presentNextVest() }
        .onChange(of: vest.isConnecting) { _, connecting in
            if !connecting && !vest.isReady { presentNextVest() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && requestedSearch && !vest.isReady && !vest.isConnecting && !vest.isScanning && selectedVest == nil {
                vest.startScan()
            }
        }
        .onAppear { if store.usesOnPhoneVestDemo { vest.beginSimulatedPairing() } }
        .onDisappear { vest.stopScan() }
    }

    private var bluetoothHelp: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    OnboardingInfoRow(symbol: "rectangle.topthird.inset.filled", title: "1. Open Control Center", detail: "Swipe down from the top-right corner of your screen.")
                    BaymoIllustration(name: "ControlCenterGuide", height: 145)
                    OnboardingInfoRow(symbol: "antenna.radiowaves.left.and.right", title: "2. Turn on Bluetooth", detail: "Tap the Bluetooth icon until it turns blue.")
                    BaymoIllustration(name: "BluetoothSwitchGuide", height: 170)
                    if poweredOff {
                        Text("Bluetooth is still off. Turn it on in Control Center to continue.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(24)
            }
            .navigationTitle("Bluetooth is turned off").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button("Back", systemImage: "chevron.left") { showsBluetoothHelp = false }
            } }
            .actionBar {
                Button {
                    vest.startScan()
                    if !poweredOff { requestedSearch = true; showsBluetoothHelp = false }
                } label: { Text("I've Turned Bluetooth On").frame(maxWidth: .infinity) }
                    .wideProminentButton().accessibilityIdentifier("bluetooth.retryPower")
            }
        }.presentationDragIndicator(.visible)
    }

    @ViewBuilder private func illustration(availableHeight: CGFloat) -> some View {
        if vest.isReady {
            VestConnectionIllustration(connected: true).frame(height: 363)
        } else if denied || poweredOff || unavailable {
            Image("BluetoothUnavailable").resizable().scaledToFit()
                .frame(maxWidth: 280).frame(height: 310).frame(maxWidth: .infinity).accessibilityHidden(true)
        } else if requestedSearch || vest.isScanning || vest.isConnecting {
            BaymoIllustration(name: "VestSearching", height: 260)
        } else {
            BaymoIllustration(name: "BluetoothPermission", height: min(414, max(230, availableHeight - 220)))
                .clipShape(IllustrationBottomCurve(depth: 28))
        }
    }

    @ViewBuilder private var actions: some View {
        if vest.isReady {
            Button { finish() } label: { Text("Continue").frame(maxWidth: .infinity) }
                .wideProminentButton().accessibilityIdentifier("bluetooth.next")
        } else if denied {
            Button(action: openSettings) { Text("Open Settings").frame(maxWidth: .infinity) }.wideProminentButton()
            later
        } else if unavailable {
            later
        } else if !vest.isScanning && !vest.isConnecting {
            Button {
                if poweredOff { showsBluetoothHelp = true }
                else {
                    requestedSearch = true
                    rejectedVests.removeAll()
                    vest.startScan()
                }
            } label: {
                Text(poweredOff ? "Find My Vest" : requestedSearch ? "Search Again" : "Continue")
                    .frame(maxWidth: .infinity)
            }.wideProminentButton().accessibilityIdentifier("bluetooth.scan")
            if poweredOff || requestedSearch { later }
        }
    }

    private var later: some View {
        Button { if let onSkip { onSkip() } else { dismiss() } } label: { Text("Not Now").frame(maxWidth: .infinity) }.wideButton().accessibilityIdentifier("bluetooth.later")
    }
    private func finish() {
        if let onContinue { onContinue() } else { dismiss() }
    }

    private func presentNextVest() {
        guard selectedVest == nil, !showsBluetoothHelp, vest.radioState == .poweredOn,
              !vest.isReady, !vest.isConnecting, requestedSearch || vest.isScanning else { return }
        selectedVest = vest.nearby.first { !rejectedVests.contains($0.id) }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
    private var title: String {
        if vest.isReady { return "Vest connected" }
        if denied { return "Allow Bluetooth for Baymo" }
        if poweredOff { return "Bluetooth is turned off" }
        if unavailable { return "Bluetooth is unavailable" }
        if vest.isConnecting { return "Connecting to your vest…" }
        if vest.isScanning { return "Searching for your vest…" }
        return "Connect your vest"
    }
    private var detail: String {
        if vest.isReady { return "The ECG vest is now connected to this phone." }
        if denied { return "Bluetooth access is needed to find and connect to your ECG vest. You can turn it on in Settings." }
        if poweredOff { return "Turn on Bluetooth to connect to your vest." }
        if unavailable { return "Bluetooth isn't available on this device, so Baymo can't connect to the vest." }
        if vest.isConnecting { return "Keep both phones nearby while the connection is set up." }
        if vest.isScanning { return "Confirm your vest when it is found." }
        return "Allow Bluetooth so Baymo can find and connect to your ECG vest."
    }
}
