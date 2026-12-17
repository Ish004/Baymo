import SwiftUI

/// Labelled electrode contacts on the vest; red contacts identify the area to check.
struct SensorDiagram: View {
    var states: [Electrode: CheckRowState]
    var childName: String
    var height: CGFloat = 236
    var usesVestLocations = false
    /// The live check shows each electrode's status (ticks, halo, green labels). The how-to guide only
    /// shows where the electrodes go, so it keeps plain dots and grey labels.
    var showsStatus = true

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            // Coordinates follow the current Figma VestFront.svg viewBox (140 × 162).
            let inset: CGFloat = usesVestLocations ? 6 : 12
            let vestWidth = min(size.width * 0.56, (size.height - inset * 2) * 140 / 162)
            let vest = CGRect(x: (size.width - vestWidth) / 2, y: inset, width: vestWidth, height: vestWidth * 162 / 140)
            ZStack {
                VestArtwork(neutral: states.values.contains { $0 == .failed })
                    .frame(width: vest.width, height: vest.height)
                    .position(x: vest.midX, y: vest.midY)
                ForEach(Electrode.allCases) { electrode in
                    let point = position(electrode, in: vest)
                    let left = electrode == .ra || electrode == .rl
                    let labelX = size.width * (left ? 0.10 : 0.90)
                    let labelOffset: CGFloat = switch electrode {
                    case .ra: -24
                    case .la: -30
                    case .v1: -8
                    case .rl: -12
                    case .ll: 18
                    }
                    let labelY = point.y + labelOffset
                    let state = states[electrode] ?? .waiting
                    Path { path in
                        path.move(to: point)
                        // Stops short of the label, which is a little wider with its tick.
                        path.addLine(to: CGPoint(x: labelX + (left ? (showsStatus ? 36 : 30) : (showsStatus ? -36 : -30)), y: labelY))
                    }.stroke(Color.baymoInk.opacity(0.65), lineWidth: 1)
                    Group {
                        if showsStatus {
                            ElectrodeDot(state: state, size: vest.width * 11.58 / 140)
                        } else {
                            Circle().fill(state == .failed ? Color.baymoEmergency : .statusWorking)
                                .frame(width: vest.width * 11.58 / 140, height: vest.width * 11.58 / 140)
                        }
                    }
                    .position(point)
                    // Each label changes with its dot: grey while waiting, green with a tick once it touches.
                    // The tick's space is always kept, so a label never shifts when it appears.
                    HStack(spacing: 2) {
                        if showsStatus {
                            Image(systemName: "checkmark").font(.system(size: 8, weight: .bold))
                                .opacity(state == .passed ? 1 : 0)
                                .scaleEffect(state == .passed ? 1 : 0.4)
                        }
                        Text(usesVestLocations ? locationName(electrode) : electrode.name)
                    }
                    .font(.system(size: 11, weight: showsStatus && (state == .passed || state == .failed) ? .semibold : .regular))
                    .foregroundStyle(showsStatus ? labelColor(for: state) : .secondary)
                    .fixedSize()
                    .position(x: labelX, y: labelY)
                    .animation(.snappy, value: state)
                }
            }
        }
        .frame(maxWidth: 350).frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private func locationName(_ electrode: Electrode) -> String {
        switch electrode {
        case .ra: "Right arm"
        case .la: "Left arm"
        case .rl: "Right leg"
        case .ll: "Left leg"
        case .v1: "Chest"
        }
    }

    private func position(_ electrode: Electrode, in vest: CGRect) -> CGPoint {
        let point: UnitPoint = switch electrode {
        case .ra: UnitPoint(x: 32.2355 / 140, y: 59.9662 / 162)
        case .la: UnitPoint(x: 91.1593 / 140, y: 61.5099 / 162)
        case .v1: UnitPoint(x: 58.7374 / 140, y: 95.2169 / 162)
        case .rl: UnitPoint(x: 22.2003 / 140, y: 124.807 / 162)
        case .ll: UnitPoint(x: 96.3038 / 140, y: 127.123 / 162)
        }
        return CGPoint(x: vest.minX + vest.width * point.x, y: vest.minY + vest.height * point.y)
    }

    private func labelColor(for state: CheckRowState) -> Color {
        switch state {
        case .waiting, .checking: .secondary
        case .passed: .electrodeOK
        case .failed: .baymoEmergency
        }
    }

    private var accessibilityText: Text {
        let failed = Electrode.allCases.filter { states[$0] == .failed }.map(\.name)
        if failed.isEmpty {
            return states.values.filter { $0 == .passed }.count == 5
                ? Text("All 5 electrodes touch the skin") : Text("Checking electrodes")
        }
        return Text("Electrodes needing attention: \(failed.formatted(.list(type: .and)))")
    }
}

#Preview {
    SensorDiagram(states: [.ra: .passed, .la: .failed, .v1: .passed, .rl: .checking], childName: "Rakha")
}

extension Color {
    /// Electrode OK from the design tokens (#248A3D).
    static let electrodeOK = Color(light: 0x248A3D, dark: 0x30D158)
}

/// One electrode on the vest. Waiting is a small grey dot (pulsing while checking); touching grows into
/// a green dot with a tick and a soft halo, so each one connecting is easy to see.
private struct ElectrodeDot: View {
    let state: CheckRowState
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        ZStack {
            if state == .passed {
                Circle().fill(Color.electrodeOK.opacity(0.2))
                    .frame(width: size * 2.3, height: size * 2.3)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
            if state == .checking && !reduceMotion {
                Circle().stroke(Color.gray.opacity(0.6), lineWidth: 1.5)
                    .frame(width: size * 2.2, height: size * 2.2)
                    .scaleEffect(pulsing ? 1 : 0.5)
                    .opacity(pulsing ? 0 : 1)
                    .onAppear {
                        withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { pulsing = true }
                    }
                    .onDisappear { pulsing = false }
            }
            Circle().fill(fill)
                .frame(width: state == .passed ? size * 1.5 : size, height: state == .passed ? size * 1.5 : size)
            if state == .passed {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.8, weight: .heavy))
                    .foregroundStyle(.white)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .default : .spring(response: 0.35, dampingFraction: 0.55), value: state)
    }

    private var fill: Color {
        switch state {
        case .waiting, .checking: Color(.systemGray3)
        case .passed: .electrodeOK
        case .failed: .baymoEmergency
        }
    }
}

/// Original designer artwork; sensor status is drawn separately by SensorDiagram.
struct VestArtwork: View {
    var neutral = false
    var body: some View {
        Image(neutral ? "VestFrontAttention" : "VestFront").resizable().scaledToFit()
    }
}

struct VestConnectionIllustration: View {
    var connected: Bool
    var showsConnectionLoss = false
    var body: some View {
        Group {
            if connected {
                Image("VestConnectedNew").resizable().scaledToFit()
            } else {
                Image(showsConnectionLoss ? "VestConnectionLost" : "VestDisconnected").resizable().scaledToFit()
            }
        }.frame(maxWidth: .infinity).accessibilityHidden(true)
    }
}
