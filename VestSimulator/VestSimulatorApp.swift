import SwiftUI

enum SimulatorLink: String, CaseIterable, Identifiable {
    case wifi, bluetooth
    var id: Self { self }
    var title: String { self == .wifi ? "Wi-Fi" : "Bluetooth" }
}

enum SimulatorDemo: String, CaseIterable, Identifiable {
    case smooth, childMoving, electrodeLosesContact, looseElectrode, vestDisconnects
    var id: Self { self }
    var title: String {
        switch self {
        case .smooth: "Smooth recording"
        case .childMoving: "Child moving"
        case .electrodeLosesContact: "Electrode loses contact"
        case .looseElectrode: "Loose electrode"
        case .vestDisconnects: "Vest disconnects"
        }
    }
}

@main
struct VestSimulatorApp: App {
    @State private var server = VestSimulatorServer()
    @State private var bluetooth = VestBLEPeripheral()
    @State private var link = SimulatorLink.wifi
    var body: some Scene {
        WindowGroup {
            SimulatorDashboard(server: server, bluetooth: bluetooth, link: $link)
                .tint(Color(red: 0, green: 0.59, blue: 0.64))
        }
    }
}

struct SimulatorDashboard: View {
    @Bindable var server: VestSimulatorServer
    @Bindable var bluetooth: VestBLEPeripheral
    @Binding var link: SimulatorLink
    @Environment(\.scenePhase) private var phase
    @AppStorage("simulator.settings.v1") private var savedSettings = Data()
    @State private var error: String?
    @State private var strips: [VestStrip] = []
    @State private var stripID: String?
    @State private var selectedDemo: SimulatorDemo?
    private let teal = Color(red: 0, green: 0.59, blue: 0.64)
    private var streamIsLive: Bool { server.isRecording || bluetooth.streamState == .streaming }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    connectionCard
                    demoCard
                    lengthCard
                    if link == .wifi {
                        signalCard
                        sensorsCard
                    } else {
                        BluetoothSimulatorCard(peripheral: bluetooth)
                    }
                    logCard
                    if let error { Text(error).foregroundStyle(.red) }
                }.padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Vest Simulator")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Text("TEST DEVICE").font(.caption2.bold()).foregroundStyle(teal) } }
        }
        .onAppear {
            strips = VestStrip.loadBundled()
            if let settings = try? JSONDecoder().decode(VestSimulationSettings.self, from: savedSettings) { server.settings = settings }
            #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-simulatorBluetoothAutoStart") {
                link = .bluetooth
                bluetooth.activate()
            }
            if arguments.contains("-simulatorAutoStart") {
                let code = arguments.firstIndex(of: "-pairingCode").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
                let port = arguments.firstIndex(of: "-listenPort").flatMap { arguments.indices.contains($0 + 1) ? UInt16(arguments[$0 + 1]) : nil } ?? 0
                do { try server.start(port: port, code: code) } catch { self.error = error.localizedDescription }
            }
            #endif
        }
        .onChange(of: phase) { _, phase in
            if phase == .background {
                server.stop()
                bluetooth.deactivate()
            } else if phase == .active, link == .bluetooth {
                bluetooth.activate()
            }
            UIApplication.shared.isIdleTimerDisabled = phase == .active && (server.isRunning || bluetooth.isAdvertising || bluetooth.streamState == .streaming)
        }
        .onChange(of: server.isRunning) { _, running in
            UIApplication.shared.isIdleTimerDisabled = running || bluetooth.isAdvertising || bluetooth.streamState == .streaming
        }
        .onChange(of: bluetooth.isAdvertising) { _, advertising in
            UIApplication.shared.isIdleTimerDisabled = phase == .active && (server.isRunning || advertising || bluetooth.streamState == .streaming)
        }
        .onChange(of: link) { _, link in
            if link == .bluetooth {
                server.stop()
                bluetooth.activate()
            } else {
                bluetooth.deactivate()
            }
        }
        .onChange(of: server.settings) { _, value in savedSettings = (try? JSONEncoder().encode(value)) ?? Data() }
    }

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Link", selection: $link) {
                ForEach(SimulatorLink.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .disabled(streamIsLive)
            .accessibilityIdentifier("vest.link")
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(connectionTitle).font(.headline)
                    Text(connectionDetail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if link == .wifi, server.isRunning {
                    Text(server.code).font(.title2.bold().monospaced()).tracking(3)
                        .accessibilityIdentifier("vest.code")
                }
            }
            if link == .wifi {
                if server.isRunning {
                    if !server.isRecording {
                        if let port = server.port { Text("Port \(String(port))").font(.caption.monospaced()).accessibilityIdentifier("vest.port") }
                        ForEach(LocalAddresses.wifi, id: \.self) { address in
                            Text(address).font(.caption.monospaced()).textSelection(.enabled)
                        }
                    }
                    HStack {
                        Button("Stop", role: .destructive) { server.stop() }.buttonStyle(.bordered)
                        if server.isPaired, !server.isRecording {
                            Button("Drop connection") { server.disconnect() }.buttonStyle(.bordered)
                        }
                    }
                } else {
                    Button("Start simulator") {
                        do { try server.start(); error = nil } catch { self.error = error.localizedDescription }
                    }.buttonStyle(.borderedProminent).accessibilityIdentifier("vest.start")
                }
                Text(server.lastEvent).font(.footnote.weight(.medium)).accessibilityIdentifier("vest.event")
            } else {
                HStack {
                    Button("Start") { bluetooth.startStreaming() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!bluetooth.canStart)
                    Button("Stop", role: .destructive) { bluetooth.stopStreaming() }
                        .disabled(bluetooth.streamState != .streaming)
                }
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(teal.opacity(0.12), in: .rect(cornerRadius: 28))
    }

    private var connectionTitle: String {
        if link == .bluetooth {
            return bluetooth.streamState == .streaming ? "Streaming" : bluetooth.isAdvertising ? "Advertising" : "Bluetooth vest"
        }
        if server.isRecording { return server.isPaired ? "Baymo connected" : "Recording" }
        if server.isPaired { return "Baymo connected" }
        if server.isRunning { return "Ready to connect" }
        return "Wi-Fi vest"
    }

    private var connectionDetail: String {
        if link == .bluetooth {
            return "\(bluetooth.radioState.rawValue) · \(bluetooth.subscribedCentralCount) subscriber\(bluetooth.subscribedCentralCount == 1 ? "" : "s")"
        }
        if server.isRecording { return "Same recording · link stays as it is" }
        if server.isRunning { return "Same Wi-Fi · enter the code in Baymo" }
        return "Synthetic ECG for a test. No patient data."
    }

    private var demoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Demo case").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(SimulatorDemo.allCases) { demo in
                    Button { apply(demo) } label: {
                        Text(demo.title)
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .padding(.horizontal, 8)
                            .background(selectedDemo == demo ? teal.opacity(0.2) : Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("vest.demo.\(demo.rawValue)")
                }
            }
            Text("Vest disconnects closes the link and ends the attempt. The other cases stay in this recording.")
                .font(.caption).foregroundStyle(.secondary)
        }.modifier(SimulatorCard())
    }

    private var lengthCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Length", value: lengthText(lengthSeconds))
            Slider(value: lengthBinding, in: 1...lengthLimit, step: 1)
                .accessibilityIdentifier("vest.duration")
            HStack {
                ForEach(lengthPresets, id: \.self) { seconds in
                    Button(lengthText(seconds)) { setLength(seconds) }
                        .font(.caption).buttonStyle(.bordered)
                }
            }
            Text("A new length keeps samples already sent and changes how much follows.")
                .font(.caption).foregroundStyle(.secondary)
        }.modifier(SimulatorCard())
    }

    private var lengthSeconds: Int {
        if link == .wifi {
            return server.isRecording && server.duration > 0 ? server.duration : server.plannedDuration
        }
        return Int(bluetooth.selectedDuration)
    }

    private var lengthLimit: Double {
        link == .wifi ? Double(VestProtocol.maxDuration) : Double(VestBLE.maximumDuration)
    }

    private var lengthPresets: [Int] {
        link == .wifi ? [30, 60, 300, 600] : [30, 300, 600, 900]
    }

    private var lengthBinding: Binding<Double> {
        Binding(get: { Double(lengthSeconds) }, set: { setLength(Int($0)) })
    }

    private func setLength(_ seconds: Int) {
        if link == .wifi {
            server.reviseDuration(seconds)
        } else if let value = UInt16(exactly: seconds) {
            bluetooth.reviseDuration(value)
        }
    }

    private func lengthText(_ seconds: Int) -> String {
        guard seconds >= 60 else { return "\(seconds) s" }
        if seconds.isMultiple(of: 60) { return "\(seconds / 60) min" }
        return "\(seconds / 60) min \(seconds % 60) s"
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Session log").font(.headline)
            if server.events.isEmpty {
                Text(link == .bluetooth ? bluetooth.statusMessage : "Nothing yet.").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(Array(server.events.prefix(4).enumerated()), id: \.offset) { _, event in
                    Text(event).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
        }.modifier(SimulatorCard())
    }

    private func apply(_ demo: SimulatorDemo) {
        selectedDemo = demo
        switch link {
        case .wifi: applyWiFi(demo)
        case .bluetooth: applyBluetooth(demo)
        }
    }

    private func applyWiFi(_ demo: SimulatorDemo) {
        switch demo {
        case .smooth:
            stripID = nil
            server.playbackStrip = nil
            server.settings.heartRate = 75
            server.settings.amplitude = 1
            server.settings.noise = 0.02
            server.settings.irregular = false
            server.settings.telemetry = VestTelemetry()
        case .childMoving:
            stripID = nil
            server.playbackStrip = nil
            server.settings.telemetry = VestTelemetry()
            server.settings.telemetry.moving = true
        case .electrodeLosesContact:
            server.settings.telemetry = VestTelemetry()
            server.settings.telemetry.contacts["v1"] = false
        case .looseElectrode:
            server.settings.telemetry = VestTelemetry()
            server.settings.telemetry.contacts["ra"] = false
        case .vestDisconnects:
            if server.isRunning { server.disconnect() }
        }
    }

    private func applyBluetooth(_ demo: SimulatorDemo) {
        switch demo {
        case .smooth:
            bluetooth.scenarioKind = .clean
            bluetooth.flatlineAllChannels = false
        case .childMoving:
            bluetooth.scenarioKind = .noise
            bluetooth.scenarioLead = .II
        case .electrodeLosesContact:
            bluetooth.scenarioKind = .leadOff
            bluetooth.scenarioLead = .V1
        case .looseElectrode:
            bluetooth.scenarioKind = .leadOff
            bluetooth.scenarioLead = .I
        case .vestDisconnects:
            bluetooth.scenarioKind = .disconnect
        }
    }

    private var signalCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Generated ECG").font(.headline)
                Spacer()
                Text(server.isRecording ? "RECORDING" : "STANDBY").font(.caption.bold()).foregroundStyle(teal)
            }
            Picker("Demo result", selection: $server.demoOutcome) {
                ForEach(VestDemoOutcome.allCases) { outcome in Text(outcome.title).tag(outcome) }
            }
            .disabled(server.isRecording)
            .accessibilityIdentifier("vest.demoResult")
            Text("Scripted outcome for Baymo's demo profile. Independent of the ECG signal; no ML analysis.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Signal", selection: $stripID) {
                Text("Synthetic").tag(Optional<String>.none)
                ForEach(strips) { strip in
                    Text(strip.name).tag(Optional(strip.id))
                }
            }
            .onChange(of: stripID) { _, id in
                server.playbackStrip = strips.first { $0.id == id }
            }
            SignalPreview(samples: server.preview).frame(height: 100)
                .background(teal.opacity(0.07), in: .rect(cornerRadius: 16))
            if server.duration > 0 {
                ProgressView(value: Double(server.sentSamples), total: Double(server.duration * VestProtocol.sampleRate))
                Text("\(server.sentSamples) samples per lead · I, II, V1 · 250 Hz · mV").font(.caption.monospaced())
            }
            if stripID == nil {
                HStack {
                    preset("Rest", heartRate: 75, noise: 0.02, irregular: false)
                    preset("Fast", heartRate: 150, noise: 0.02, irregular: false)
                    preset("Irregular", heartRate: 105, noise: 0.04, irregular: true)
                    preset("Noise", heartRate: 90, noise: 0.5, irregular: false)
                }
                LabeledContent("Heart rate", value: "\(Int(server.settings.heartRate)) bpm")
                Slider(value: $server.settings.heartRate, in: 30...220, step: 1)
                LabeledContent("Amplitude", value: String(format: "%.1f mV", server.settings.amplitude))
                Slider(value: $server.settings.amplitude, in: 0.1...3, step: 0.1)
                LabeledContent("Noise", value: String(format: "%.2f", server.settings.noise))
                Slider(value: $server.settings.noise, in: 0...0.6, step: 0.01)
                Toggle("Irregular timing", isOn: $server.settings.irregular)
                Text("Changes apply to the next samples in this recording. Presets are test signals, not clinical labels.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Loops the vest file as I, II and V1 at 250 Hz. The file's own rate is resampled. This is a test playback, not a new measurement.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(20).background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 28))
    }

    private var sensorsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sensors & faults").font(.headline)
            Toggle("Vest powered on", isOn: $server.settings.telemetry.connected)
                .accessibilityIdentifier("vest.power")
            Toggle("Heartbeat signal", isOn: $server.settings.telemetry.heartbeat)
            Toggle("Movement", isOn: $server.settings.telemetry.moving).accessibilityIdentifier("vest.movement")
            LabeledContent("Battery", value: "\(server.settings.telemetry.battery)%")
            Slider(value: Binding(get: { Double(server.settings.telemetry.battery) }, set: { server.settings.telemetry.battery = Int($0) }), in: 0...100, step: 1)
            Divider()
            ForEach(VestProtocol.electrodes, id: \.self) { key in
                Toggle(electrodeName(key), isOn: Binding(get: { server.settings.telemetry.contacts[key] == true }, set: { server.settings.telemetry.contacts[key] = $0 }))
                    .accessibilityIdentifier("vest.electrode.\(key)")
            }
            Text("Power, movement, and electrodes change the next samples and stay in this recording.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Reset sensors") { server.settings.telemetry = VestTelemetry() }
        }.padding(20).background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 28))
    }
    private func preset(_ title: String, heartRate: Double, noise: Double, irregular: Bool) -> some View {
        Button(title) { server.settings.heartRate = heartRate; server.settings.noise = noise; server.settings.irregular = irregular }
            .font(.caption).buttonStyle(.bordered)
    }
    private func electrodeName(_ key: String) -> String {
        ["ra": "Right arm", "la": "Left arm", "rl": "Right leg", "ll": "Left leg", "v1": "Chest"][key] ?? key
    }
}

private struct SimulatorCard: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 28))
    }
}

struct SignalPreview: View {
    let samples: [Float]
    var body: some View {
        Canvas { context, size in
            guard samples.count > 1 else { return }
            var path = Path()
            for (index, sample) in samples.enumerated() {
                let point = CGPoint(x: Double(index) / Double(samples.count - 1) * size.width, y: size.height * (0.65 - Double(sample) * 0.25))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(.teal), lineWidth: 1.5)
        }.accessibilityLabel("Synthetic ECG preview")
    }
}
