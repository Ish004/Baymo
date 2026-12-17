import SwiftUI

/// The same urgent-help destination from Home, a symptom outcome, or a recording.
/// First-aid steps are a marked draft (`CareContent.firstAidApproved`) until RSAB approves them.
struct EmergencyView: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var symptoms: [Symptom] = []
    var note = ""
    var isUrgent = false
    var closeTitle = "Back"
    var closeIdentifier = "emergency.done"
    var onClose: (() -> Void)? = nil
    @State private var logsSymptoms = false
    @State private var openGuide: FirstAidGuide.Kind?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 20) {
                    Image("HospitalHelp").resizable().scaledToFit()
                        .frame(width: 150, height: 150).accessibilityHidden(true)
                    VStack(spacing: 8) {
                        Text(isUrgent ? "Go to the hospital now" : "Get Help")
                            .font(.title.bold()).foregroundStyle(isUrgent ? Color(light: 0x582222, dark: 0xFFD7D7) : .primary).multilineTextAlignment(.center)
                            .accessibilityIdentifier(isUrgent ? "symptoms.outcome.title" : "emergency.title")
                        Text(!isUrgent
                             ? "If \(store.child.firstName) is visibly unwell, call \(CareContent.ambulanceNumber) first."
                             : CareContent.urgencyDetail(.getHelpNow).text)
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    if !symptoms.isEmpty || !note.isEmpty {
                        SavedSymptomsSummary(signs: symptoms, note: note)
                    }
                    firstAid(proxy: proxy)
                    if !isUrgent {
                        // Logging what happened helps the doctor later; it never replaces calling for help.
                        Button { logsSymptoms = true } label: {
                            Label("Log Symptoms", systemImage: "waveform.path.ecg.magnifyingglass")
                        }.accessibilityIdentifier("emergency.logSymptoms")
                        if !store.preferences.emergencyContactPhone.filter(\.isNumber).isEmpty {
                            Button {
                                call(store.preferences.emergencyContactPhone)
                            } label: {
                                Label(store.preferences.emergencyContactName.isEmpty ? "Call emergency contact" : "Call \(store.preferences.emergencyContactName)", systemImage: "person.crop.circle")
                            }
                        }
                        if !CareContent.symptomWordingApproved { DraftBadge() }
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                .padding(.top, isUrgent ? 40 : 0)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        .background {
            LinearGradient(colors: [.baymoBackground, .baymoDisconnectedSurface, .baymoDisconnectedSurface], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        // A bar, not an inset: the steps scroll under it with the system edge effect, never through the buttons.
        .actionBar {
                Button { call(CareContent.ambulanceNumber) } label: {
                    Label("Call \(CareContent.ambulanceNumber)", systemImage: "phone.fill").frame(maxWidth: .infinity)
                }.wideProminentButton(tint: .baymoEmergencyButton)
                    .accessibilityIdentifier("emergency.callAmbulance")
                if !isUrgent {
                    Button("Can't get through? Call \(CareContent.generalEmergencyNumber)") {
                        call(CareContent.generalEmergencyNumber)
                    }.font(.footnote).padding(.vertical, 4)
                }
                Button {
                    if let onClose { onClose() } else { dismiss() }
                } label: {
                    Text(closeTitle).frame(maxWidth: .infinity)
                }.wideButton().accessibilityIdentifier(closeIdentifier)
        }
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        .sheet(isPresented: $logsSymptoms) {
            // "Record a Check Now" hands over to Today, the same way a reminder starts a check.
            NoteSignFlowView { _ in store.pendingRecordingStart = true }
        }
    }

    /// Pick what's happening, then follow numbered steps. One situation open at a time, so the steps stay short.
    private func firstAid(proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What's happening?").font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            ForEach(CareContent.firstAidGuides(childName: store.child.firstName)) { guide in
                FirstAidCard(guide: guide, isOpen: openGuide == guide.kind) {
                    withAnimation(.snappy) { openGuide = openGuide == guide.kind ? nil : guide.kind }
                    if openGuide == guide.kind {
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(250))
                            withAnimation { proxy.scrollTo(guide.kind, anchor: .top) }
                        }
                    }
                }
                .id(guide.kind)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func call(_ number: String) {
        let digits = number.filter { $0.isNumber || $0 == "+" }
        guard !digits.isEmpty, let url = URL(string: "tel:\(digits)") else { return }
        openURL(url)
    }
}

/// Shared read-only summary for symptoms saved independently and after an ECG.
struct SavedSymptomsSummary: View {
    var signs: [Symptom]
    var note = ""

    var body: some View {
        // As in the design: the label on top, the symptoms listed underneath. Always a white card,
        // so it never looks like a glass button.
        VStack(alignment: .leading, spacing: 10) {
            Label(signs.isEmpty ? "Note" : "Symptoms", systemImage: "list.clipboard")
                .font(.subheadline).foregroundStyle(.secondary)
            ForEach(signs) { sign in
                Label {
                    Text(sign.shortTitle)
                } icon: {
                    Image(systemName: sign.symbol).foregroundStyle(.tint).frame(width: 28)
                }
                .font(.body)
            }
            if !note.isEmpty {
                Text(note).font(signs.isEmpty ? .body : .subheadline)
                    .foregroundStyle(signs.isEmpty ? .primary : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }
}

/// A situation that opens into numbered steps, like a first-aid app's step list.
struct FirstAidCard: View {
    let guide: FirstAidGuide
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 14) {
                    // A plain tinted symbol, as on every other row in the app: no badge behind it.
                    Image(systemName: guide.symbol)
                        .font(.title3).foregroundStyle(Color.baymoEmergencyButton)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(guide.title).font(.headline).foregroundStyle(.primary)
                        Text(guide.detail).font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .padding(16)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Showing steps" : "")
            .accessibilityHint(isOpen ? "Hides the steps" : "Shows the steps")
            .accessibilityIdentifier("emergency.firstAid.\(guide.kind.rawValue)")

            if isOpen {
                Divider().padding(.horizontal, 16)
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(guide.steps.enumerated()), id: \.element.id) { index, step in
                        // Numbered, because the order matters in an emergency; set like a printed list,
                        // with the number in the same column as the card's symbol.
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text("\(index + 1)")
                                .font(.body.bold()).monospacedDigit()
                                .foregroundStyle(Color.baymoEmergencyButton)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(step.title).font(.body.weight(.semibold))
                                Text(step.detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Step \(index + 1). \(step.title). \(step.detail)")
                    }
                }
                .padding(16)
                .transition(.opacity)
                .accessibilityIdentifier("emergency.steps.\(guide.kind.rawValue)")
            }
        }
        .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
    }
}

#Preview { EmergencyView().environment(DemoStore()) }
