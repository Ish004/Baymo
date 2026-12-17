import SwiftUI

struct BluetoothSimulatorCard: View {
    @Bindable var peripheral: VestBLEPeripheral

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Generated ECG").font(.headline)
                Spacer()
                Text(peripheral.streamState == .streaming ? "RECORDING" : "STANDBY")
                    .font(.caption.bold()).foregroundStyle(Color(red: 0, green: 0.59, blue: 0.64))
            }
            Text(peripheral.statusMessage).font(.footnote).foregroundStyle(.secondary)
            if peripheral.strips.isEmpty {
                Text("Vest strips are missing.").foregroundStyle(.red)
            } else {
                Picker("Strip", selection: $peripheral.selectedStripId) {
                    ForEach(peripheral.strips) { strip in
                        Text(strip.name).tag(Optional(strip.id))
                    }
                }
            }
            Picker("Demo result", selection: $peripheral.demoOutcome) {
                ForEach(VestDemoOutcome.allCases) { outcome in
                    Text(outcome.title).tag(outcome)
                }
            }
            .disabled(peripheral.streamState == .streaming)
            .accessibilityIdentifier("vest.demoResult")
            Text("Choose before recording. Scripted results require the demo baseline in Baymo; they do not analyse the selected ECG strip.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Fault", selection: $peripheral.scenarioKind) {
                ForEach(VestBLEScenarioKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            if peripheral.scenarioKind.needsLead {
                Picker("Lead", selection: $peripheral.scenarioLead) {
                    ForEach(VestBLELead.allCases) { lead in
                        Text(lead.displayName).tag(lead)
                    }
                }
            }
            if peripheral.scenarioKind == .flatline {
                Toggle("All channels", isOn: $peripheral.flatlineAllChannels)
            }
            LabeledContent("Packets sent", value: "\(peripheral.packetsSent)")
            LabeledContent("Dropped by scenario", value: "\(peripheral.packetsDroppedByScenario)")
            Text("Changes apply to the next samples in this recording. Five leads at 250 Hz. A dropped packet or a bad CRC leaves a gap.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 28))
        .onChange(of: peripheral.scenarioKind) { _, _ in peripheral.scenarioChanged() }
        .onChange(of: peripheral.scenarioLead) { _, _ in peripheral.scenarioChanged() }
        .onChange(of: peripheral.flatlineAllChannels) { _, _ in peripheral.scenarioChanged() }
    }
}
