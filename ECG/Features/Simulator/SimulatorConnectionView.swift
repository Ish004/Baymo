import SwiftUI
import Network

struct SimulatorConnectionView: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var discovery = VestDiscovery()
    @State private var code = ""
    @FocusState private var enteringCode: Bool
    @State private var connecting = false
    @State private var error: String?
    @State private var host = ""
    @State private var port = ""
    @State private var connectionTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if store.externalVest.isPaired {
                    VestConnectionIllustration(connected: true).frame(height: 250)
                } else {
                    BaymoIllustration(name: "VestSearching", height: 190)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text(store.externalVest.isPaired ? "Vest connected" : "Connect over Wi-Fi")
                        .font(.title2.bold()).foregroundStyle(.tint)
                    Text("Open Vest Simulator on the other phone. Keep both apps open on the same Wi-Fi.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if store.externalVest.isPaired {
                    VStack(alignment: .leading, spacing: 18) {
                        Label(store.externalVest.peerName, systemImage: "checkmark.circle.fill").foregroundStyle(.tint)
                        if let battery = store.externalVest.battery { LabeledContent("Simulated battery", value: "\(battery)%") }
                        Button("Disconnect", role: .destructive) { store.externalVest.disconnect(); discovery.start() }
                    }.card(cornerRadius: 24)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Code shown on the simulator").font(.headline)
                        TextField("6-digit code", text: $code).keyboardType(.numberPad).focused($enteringCode)
                            .font(.title2.monospaced()).padding(16)
                            .background(Color.baymoNeutral, in: .rect(cornerRadius: 18))
                            .accessibilityIdentifier("simulator.code")
                            .onChange(of: code) { _, value in
                                code = String(value.filter(\.isNumber).prefix(6))
                                if code.count == 6 { enteringCode = false }
                            }
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Nearby simulators").font(.headline)
                        ForEach(discovery.peers) { peer in
                            Button { connect(peer.endpoint) } label: {
                                HStack { Image(systemName: "wifi"); Text(peer.name); Spacer(); Image(systemName: "chevron.right") }
                                    .padding(16).background(Color.baymoSurface, in: .rect(cornerRadius: 20))
                            }.buttonStyle(.plain)
                                .disabled(connecting || code.count != 6)
                                .accessibilityIdentifier("simulator.peer")
                        }
                        if discovery.peers.isEmpty {
                            HStack(spacing: 12) { ProgressView(); Text("Looking for simulators…").font(.subheadline) }
                            Text("Allow Local Network access in Settings for both apps. Guest Wi-Fi may block connections between phones.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Connect by address").font(.headline)
                        TextField("IP address", text: $host).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("simulator.host")
                        Divider()
                        TextField("Port shown on simulator", text: $port).keyboardType(.numberPad)
                            .accessibilityIdentifier("simulator.port")
                        Button(connecting ? "Connecting…" : "Connect") {
                            guard let value = UInt16(port), value > 0, let endpointPort = NWEndpoint.Port(rawValue: value) else { return }
                            connect(.hostPort(host: NWEndpoint.Host(host.trimmingCharacters(in: .whitespaces)), port: endpointPort))
                        }.disabled(connecting || host.isEmpty || UInt16(port) == nil || port == "0" || code.count != 6)
                            .accessibilityIdentifier("simulator.connect")
                    }.card(cornerRadius: 24)
                }
                if let error = error ?? discovery.error { Text(error).font(.subheadline).foregroundStyle(.red) }
                Text("Test signals only. No profile, notes or baseline are sent to the simulator.")
                    .font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: 500).frame(maxWidth: .infinity).padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { BaymoClinicalBackground() }
        .navigationTitle("Wi-Fi vest").navigationBarTitleDisplayMode(.inline)
        .actionBar {
            if store.externalVest.isPaired {
                Button { dismiss() } label: { Text("Next").frame(maxWidth: .infinity) }.wideProminentButton()
            }
        }
        .onAppear { discovery.start() }
        .onDisappear { discovery.stop(); connectionTask?.cancel() }
    }

    private func connect(_ endpoint: NWEndpoint) {
        connecting = true; error = nil
        connectionTask = Task {
            defer { connecting = false }
            do {
                try await store.externalVest.connect(to: endpoint, code: code)
                store.preferences.externalSimulatorEnabled = true
                store.preferences.vestLink = .wifi
                store.preferredDevice = .vest
            } catch is CancellationError { }
            catch { self.error = error.localizedDescription }
        }
    }
}

struct VestSourcePicker: View {
    @Environment(DemoStore.self) private var store
    var body: some View {
        VStack(spacing: 10) {
            source(.bluetooth, title: "Bluetooth vest", subtitle: "Connect to another iPhone", icon: "dot.radiowaves.left.and.right")
            source(.wifi, title: "Wi-Fi simulator", subtitle: "Another iPhone on the same network", icon: "wifi")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("simulator.source")
        if store.chosenDevice == .vest, store.preferences.resolvedVestLink == .wifi {
            NavigationLink { SimulatorConnectionView() } label: {
                Label(store.externalVest.isPaired ? "Simulator connected" : "Connect Vest Simulator", systemImage: "iphone.radiowaves.left.and.right")
            }.accessibilityIdentifier("simulator.open")
        }
        if store.chosenDevice == .vest, store.preferences.resolvedVestLink == .bluetooth {
            NavigationLink { BluetoothConnectionView() } label: {
                Label(store.bluetoothVest.isReady ? "Bluetooth vest connected" : "Connect Bluetooth vest", systemImage: "dot.radiowaves.left.and.right")
            }.accessibilityIdentifier("simulator.bluetooth")
        }
    }

    private func source(_ choice: VestLinkChoice, title: String, subtitle: String, icon: String) -> some View {
        let selected = store.chosenDevice == .vest && store.preferences.resolvedVestLink == choice
        return Button {
            store.preferences.vestLink = choice
            store.preferences.externalSimulatorEnabled = choice == .wifi
            store.preferredDevice = .vest
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title2).foregroundStyle(.tint).frame(width: 30)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .gray)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.baymoSurface : .baymoNeutral, in: .rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("source.\(choice.rawValue)")
    }
}
