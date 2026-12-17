import SwiftUI

extension Color {
    static let baymoBackground = Color(light: 0xFFFFFF, dark: 0x101D23)
    /// Filled buttons. Light mode is the accent; dark mode uses a deeper teal, because white text on the
    /// light dark-mode accent (#54D9DB) is about 1.7:1. #007F88 with white is about 4.9:1 (WCAG AA).
    static let baymoButton = Color(light: 0x00919E, dark: 0x007F88)
    static let baymoSurface = Color(light: 0xE4F8FA, dark: 0x18383D)
    static let baymoCard = Color(light: 0xF2F8F9, dark: 0x1B2D35)
    static let baymoInk = Color(light: 0x173B48, dark: 0xD8F1F3)
}

struct BaymoWave: Shape {
    var depth: CGFloat = 0.16
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 0, y: rect.height * depth))
            path.addCurve(to: CGPoint(x: rect.width, y: rect.height * depth * 0.5),
                          control1: CGPoint(x: rect.width * 0.4, y: rect.height * -depth),
                          control2: CGPoint(x: rect.width * 0.55, y: rect.height * depth * 2.6))
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
            path.closeSubpath()
        }
    }
}

struct BaymoBackground: View {
    var waveFraction: CGFloat = 0.35
    var body: some View {
        GeometryReader { proxy in
            Color.baymoBackground
                .overlay(alignment: .bottom) {
                    // The Figma onboarding wave: a soft teal band under the content, behind the buttons.
                    BaymoWave(depth: 0.18)
                        .fill(LinearGradient(colors: [.baymoSurface.opacity(0.45), Color(light: 0xC9F0F3, dark: 0x19494F)], startPoint: .top, endPoint: .bottom))
                        .frame(height: proxy.size.height * 0.2)
                }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct BaymoIllustration: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = false
    let name: String
    var height: CGFloat = 240

    private var motionResource: String? {
        switch name {
        case "MotherWelcome": "welcome"
        case "MotherVest": "checkECG"
        case "ChildProfileReady": "profileConnected"
        case "NotificationPhone": "notification"
        case "VestConnected": "vestConnected"
        case "BluetoothPermission": "bluetoothAllow"
        case "CareTeamIllustration": "careTeam"
        case "ControlCenterGuide": "controlCenter"
        case "VestSearching": "vestSearching"
        case "MotherProcessing": "recordingComplete"
        case "MotherComparing": "recordingProcessing"
        default: nil
        }
    }

    var body: some View {
        Group {
            if let motionResource, !reduceMotion {
                AnimatedIllustration(resource: motionResource, fallbackName: name,
                                     isActive: isVisible && scenePhase == .active)
                    .id(motionResource)
            } else if let motionResource,
                      let url = Bundle.main.resourceURL?.appendingPathComponent("IllustrationMotion/\(motionResource)/poster.png"),
                      let poster = UIImage(contentsOfFile: url.path) {
                Image(uiImage: poster).resizable().scaledToFit()
            } else {
                Image(name).resizable().scaledToFit()
            }
        }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
    }
}

/// Shared lower arc of the onboarding artwork. The top is never cropped.
struct IllustrationBottomCurve: Shape {
    var depth: CGFloat = 26
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: rect.maxX, y: 0))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - depth))
            path.addQuadCurve(to: CGPoint(x: 0, y: rect.maxY - depth),
                              control: CGPoint(x: rect.midX, y: rect.maxY + depth))
            path.closeSubpath()
        }
    }
}

struct ChildAvatar: View {
    let photo: Data?
    var size: CGFloat = 44
    var body: some View {
        Group {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "person.fill").resizable().scaledToFit()
                    .padding(size * 0.29).foregroundStyle(Color.primary)
                    .background(Color.baymoNeutral)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
    }
}

extension Color {
    static let baymoEmergency = Color(light: 0xFF3545, dark: 0xFF3545)
    /// The design's red button (Call 119): calmer than system red, still clearly urgent.
    static let baymoEmergencyButton = Color(light: 0xE85B52, dark: 0xE85B52)
    static let baymoNeutral = Color(light: 0xF4F4F4, dark: 0x27353B)
    static let baymoWarningSurface = Color(light: 0xFFFAE9, dark: 0x3B351F)
    static let baymoDisconnectedSurface = Color(light: 0xFFF2F2, dark: 0x3A252C)
    static let baymoAttention = Color(light: 0xFFDD45, dark: 0xB79C22)
}

/// The same quiet dotted paper is used for preparation, connection and results.
struct BaymoClinicalBackground: View {
    var neutral = false
    var attention = false
    var fillsPage = false
    var showsWave = true
    var interrupted = false
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                Color.baymoBackground
                if fillsPage {
                    LinearGradient(colors: neutral ? [.baymoNeutral, .baymoBackground] : [.baymoBackground, attention ? Color(light: 0xFFF4B9, dark: 0x3B351F) : .baymoSurface], startPoint: .top, endPoint: .bottom)
                }
                Canvas { context, size in
                    for x in stride(from: 8.0, to: size.width, by: 16) {
                        for y in stride(from: 8.0, to: size.height, by: 16) {
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.5, height: 2.5)), with: .color(neutral ? .gray.opacity(0.06) : attention ? .baymoAttention.opacity(0.12) : .accentColor.opacity(fillsPage ? 0.035 : 0.07)))
                        }
                    }
                }
                if showsWave {
                    // The design's soft glow rising from the bottom, tinted by what the screen is saying.
                    // Every check and result screen uses it, so Signal Lost and Changes detected match.
                    Ellipse()
                        .fill(glow)
                        .frame(width: geometry.size.width * 1.5, height: geometry.size.height * 0.5)
                        .offset(y: geometry.size.height * 0.3)
                        .blur(radius: 70)
                }
            }
        }
        .ignoresSafeArea().accessibilityHidden(true)
    }

    /// Red when the check stopped, yellow for a change, grey when unclear, teal otherwise.
    private var glow: Color {
        if interrupted { return Color(light: 0xFFB8BC, dark: 0x5A2A32) }
        if attention { return Color(light: 0xFFE27F, dark: 0x564716) }
        if neutral { return Color(light: 0xD8DCE0, dark: 0x323D46) }
        return Color(light: 0xA9E6EA, dark: 0x1A5157)
    }
}

struct RecordingWater: View {
    let progress: Double
    var attention = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(paused: reduceMotion)) { context in
                let phase = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate * 0.65
                let color = attention ? Color(light: 0xFFF3A9, dark: 0x514725) : Color(light: 0xADEBF0, dark: 0x19494F)
                let height = geometry.size.height * (0.04 + 0.96 * min(max(progress, 0), 1))
                ZStack(alignment: .bottom) {
                    Waterline(phase: phase + 2).fill(color.opacity(0.75)).frame(height: height + 26)
                    Waterline(phase: phase)
                        .fill(.linearGradient(colors: [Color.baymoBackground.opacity(0.85), color], startPoint: .top, endPoint: .bottom))
                        .frame(height: height)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                // The timer publishes whole seconds. Spread each level change over the
                // entire interval instead of inheriting the timer's short default animation.
                .animation(reduceMotion ? nil : .linear(duration: 1), value: progress)
            }
        }
        .ignoresSafeArea().accessibilityHidden(true)
    }
}

private struct Waterline: Shape {
    var phase: Double
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 26))
            for x in stride(from: 0.0, through: rect.width, by: 2) {
                let y = 26 + sin(x / rect.width * .pi * 3 + phase) * 14 + cos(x / rect.width * .pi * 5 - phase) * 6
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
            path.closeSubpath()
        }
    }
}

struct BaymoSteps: View {
    let steps: [String]
    var color: Color = .accentColor
    var compact = false
    var textFont: Font? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 0) {
                        Circle().fill(color).frame(width: 9, height: 9).padding(.top, 5)
                        Rectangle().fill(color.opacity(0.25)).frame(width: 1)
                            .opacity(index == steps.count - 1 ? 0 : 1)
                    }.frame(width: 10)
                    Text(step).font(textFont ?? (compact ? .footnote : .subheadline)).fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, index == steps.count - 1 ? 0 : compact ? 12 : 20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Quiet, full-page tint used for the activity journal and patient profile.
struct BaymoJournalBackground: View {
    var body: some View {
        Color(light: 0xF7F7FC, dark: 0x1C202A).ignoresSafeArea().accessibilityHidden(true)
    }
}

struct BaymoFormCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
    }
}

/// Authored Figma result artwork. Unanalysed captures deliberately have no success mark.
struct ResultIllustration: View {
    let status: RecordingStatus
    var demo = false
    var body: some View {
        Group {
            switch status {
            case .noChange: Image("ResultUsual").resizable().scaledToFit()
            case .abnormal: Image("ResultChanged").resizable().scaledToFit()
            case .unsure: Image("ResultUnclear").resizable().scaledToFit()
            case .notAnalyzed:
                if demo { Image("ResultUsual").resizable().scaledToFit() }
                else { Image(systemName: "tray.and.arrow.down").font(.system(size: 62)).foregroundStyle(.tint) }
            }
        }
        .frame(width: status == .abnormal ? 262 : status == .unsure ? 216 : 198,
               height: status == .abnormal ? 92 : 78)
        .accessibilityHidden(true)
    }
}

/// The clinical vocabulary and routing stay unchanged; only the selection layout changes.
struct SymptomGrid: View {
    @Binding var selection: Set<Symptom>
    @State private var offersLegacyFever = false
    @Environment(\.dynamicTypeSize) private var typeSize
    // Preserve legacy selections when editing, while new notes use the eight designed choices.
    private var loggingChoices: [Symptom] {
        let choices: [Symptom] = [.fainted, .racingHeart, .suddenlyWeak, .seizure, .tiresQuickly, .chestPain, .breathing, .worried]
        return offersLegacyFever || selection.contains(.fever) ? choices + [.fever] : choices
    }
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
            ForEach(loggingChoices) { symptom in
                let selected = selection.contains(symptom)
                Button {
                    if selected { selection.remove(symptom) } else { selection.insert(symptom) }
                } label: {
                    // iOS multi-select: an empty circle that fills with a checkmark, as in Mail, Photos and Reminders.
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top) {
                            Image(systemName: symptom.symbol).font(.title3).foregroundStyle(.tint)
                            Spacer()
                            // A checkbox, not a radio circle: several symptoms can be picked at once.
                            Image(systemName: selected ? "checkmark.square.fill" : "square")
                                .font(.title3)
                                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(.tertiaryLabel)))
                                .contentTransition(.symbolEffect(.replace))
                        }
                        Text(symptom.shortTitle).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14).frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
                    .background(selected ? Color.baymoSurface : .baymoBackground, in: .rect(cornerRadius: 20))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20)
                            .strokeBorder(selected ? Color.accentColor : Color(.separator).opacity(0.6), lineWidth: selected ? 1.5 : 0.5)
                    }
                    .contentShape(.rect(cornerRadius: 20))
                }.buttonStyle(.plain)
                    .sensoryFeedback(.selection, trigger: selected)
                    .accessibilityLabel(symptom.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("symptom.\(symptom.rawValue)")
            }
        }.onAppear { offersLegacyFever = selection.contains(.fever) }
    }
}

/// Instruction timelines used by the connection and recovery designs.
struct BaymoInstructionSteps: View {
    let steps: [(title: String, detail: String)]
    var color: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(steps.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 0) {
                        Circle().fill(color).frame(width: 9, height: 9).padding(.top, 6)
                        Rectangle().fill(index == steps.count - 1 ? .clear : color.opacity(0.35))
                            .frame(width: 1).frame(maxHeight: .infinity)
                    }.frame(width: 10)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(steps[index].title).font(.body.weight(.semibold))
                        Text(steps[index].detail).font(.subheadline).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, index == steps.count - 1 ? 0 : 22)
                }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
