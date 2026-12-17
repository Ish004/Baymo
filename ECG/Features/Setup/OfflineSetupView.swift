import SwiftUI

/// First-visit setup. Two local demo codes: 123456 uses Vest Simulator on a second phone, 112233 simulates the vest
/// on this phone. Any other code links to the Mac that is showing it.
struct SetupFlowView: View {
    private enum Page: String, CaseIterable {
        case welcome, purpose, overview, profile, profileReady, vest, notifications, reminders
    }

    /// Demo with Vest Simulator on a second phone, over Bluetooth or Wi-Fi.
    private static let demoCode = "123456"
    /// Demo on one phone: the vest is simulated here until RCBE delivers the real one.
    private static let onPhoneDemoCode = "112233"

    @Environment(DemoStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var requestingNotifications = false
    @State private var showsPrivacy = false
    @State private var doctorCode = ""
    @State private var invalidCode = false
    @State private var clinicLinked = false
    @State private var linkModel = ClinicLinkModel()
    @FocusState private var codeFocused: Bool

    private var page: Page {
        if store.preferences.onboardingPage == "privacy" { return .overview }
        if let name = store.preferences.onboardingPage, let saved = Page(rawValue: name) { return saved }
        // Preserve the meaning of unfinished setup saved by earlier versions.
        return [.welcome, .overview, .profile, .purpose, .notifications][min(max(store.preferences.setupStep, 0), 4)]
    }

    var body: some View {
        NavigationStack {
            Group {
                if page == .vest {
                    BluetoothConnectionView(onContinue: { go(.notifications) }, onSkip: { go(.notifications) })
                } else {
                    GeometryReader { geometry in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 28) {
                                content
                            }
                            .frame(maxWidth: 500, alignment: .leading)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 24)
                            .padding(.top, page == .welcome || page == .notifications ? 12 : page == .reminders ? 0 : 20)
                            .padding(.bottom, 24)
                            .frame(minHeight: geometry.size.height, alignment: .top)
                            .id(page)
                            .transition(.opacity)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .scrollBounceBehavior(.basedOnSize)
                        .id(page)
                    }
                }
            }
            .background {
                if page == .vest { Color.baymoBackground.ignoresSafeArea() }
                else if page == .welcome {
                    BaymoBackground()
                    VStack { Color.baymoSurface.frame(height: 260); Spacer() }.ignoresSafeArea()
                }
                else if page == .notifications { Color.baymoBackground.ignoresSafeArea() }
                else if page == .reminders {
                    LinearGradient(stops: [
                        .init(color: .baymoBackground, location: 0.15),
                        .init(color: Color(light: 0xD7FAFC, dark: 0x193C43), location: 0.85)
                    ], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                }
                else { BaymoBackground() }
            }
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if page == .welcome {
                        Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                    } else {
                        Button("Back", systemImage: "chevron.left", action: back)
                            .accessibilityIdentifier("setup.back")
                    }
                }
                .sharedBackgroundVisibility(page == .welcome ? .hidden : .automatic)
            }
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if page != .vest {
                    VStack(spacing: 10) { actions }
                        .padding(.horizontal, 22).padding(.top, 12)
                }
            }
            .sheet(isPresented: $showsPrivacy) {
                NavigationStack {
                    TermsView().actionBar {
                        Button { showsPrivacy = false } label: { Text("Got It").frame(maxWidth: .infinity) }
                            .wideProminentButton().accessibilityIdentifier("setup.privacyDone")
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: page)
            .onChange(of: linkModel.phase) { _, phase in
                if phase == .failed { invalidCode = true }
                guard phase == .linked, let payload = linkModel.payload else { return }
                store.applyClinicLink(payload)
                clinicLinked = true
                codeFocused = false
                go(.profileReady)
            }
        }
    }

    @ViewBuilder private var content: some View {
        @Bindable var store = store
        switch page {
        case .welcome:
            BaymoIllustration(name: "MotherWelcome", height: 464)
                // Keep the lower edge of the artwork behind the curved mask,
                // rather than leaving a flat hem floating above the arc.
                .visualEffect { content, geometry in
                    content.offset(y: max(0, (geometry.size.height - geometry.size.width * 423 / 418.161835) / 2))
                }
                .frame(height: 452, alignment: .top)
                .background(Color.baymoSurface)
                .clipShape(IllustrationBottomCurve(depth: 100))
                .padding(.horizontal, -24)
            heading("Welcome to Baymo", "Record your child's heart at home and keep their care team informed.", centered: true)
                .padding(.horizontal, 24)
        case .overview:
            heading("What we record", "Here's what we collect in our app.")
            VStack(spacing: 32) {
                OnboardingInfoRow(symbol: "heart", title: "Heart recordings", detail: "ECG recordings from your child's ECG vest.")
                OnboardingInfoRow(symbol: "list.clipboard", title: "Symptoms & context", detail: "How your child feels during each recording.")
                OnboardingInfoRow(symbol: "calendar.badge.clock", title: "Recording history", detail: "Dates, times and recording status.")
            }.padding(20).background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
            privacyLink
        case .profile:
            VStack(alignment: .leading, spacing: 24) {
                heading("Enter Doctor Code", ClinicLinkCopy.subtitle)
                DoctorCodeField(code: $doctorCode, isInvalid: invalidCode, focused: $codeFocused,
                                identifier: "setup.doctorCode") {
                    if doctorCode.count == 6 { next() }
                }
                .onChange(of: doctorCode) { invalidCode = false }
                if linkModel.phase == .connecting {
                    Label { Text(ClinicLinkCopy.connecting) } icon: { ProgressView().controlSize(.small) }
                        .font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("setup.connecting")
                }
                if invalidCode {
                    DoctorCodeError()
                        .accessibilityIdentifier("setup.codeHint")
                }
            }.padding(.top, 44)
        case .profileReady:
            BaymoIllustration(name: "ChildProfileConnected", height: 215)
            heading(ClinicLinkCopy.connectedTitle, ClinicLinkCopy.connectedDetail, centered: true)
            VStack(spacing: 18) {
                profileRow("Full name", value: store.child.name, symbol: "person.crop.circle")
                Divider().padding(.leading, 38)
                profileRow("Date of birth", value: store.child.birthDate.formatted(.dateTime.day().month(.wide).year()), symbol: "calendar.and.person")
                Divider().padding(.leading, 38)
                profileRow("Heart condition", value: store.preferences.conditionTitle(fallback: store.child.condition.title), symbol: "heart.text.square")
            }.padding(24).background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.primary.opacity(0.08)))
        case .purpose:
            BaymoIllustration(name: "CareTeamIllustration", height: 404)
                .frame(height: 380, alignment: .top)
                .clipShape(IllustrationBottomCurve(depth: 70))
                .padding(.horizontal, -24)
            heading("This app doesn't replace medical advice", "It records your child's heart activity for their care team to review. It doesn't replace professional diagnosis.", centered: true)
        case .vest:
            EmptyView() // The shared connection flow supplies this entire page.
        case .reminders:
            BaymoIllustration(name: "ReminderTimes", height: 200)
            heading("Set reminder times", reminderDescription, centered: true)
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 0) {
                    let times = store.parentReminderTimes
                    ForEach(times.indices, id: \.self) { index in
                        HStack(spacing: 12) {
                            Image(systemName: "bell").foregroundStyle(.tint).frame(width: 24)
                            DatePicker(reminderTitle(index), selection: Binding(
                                get: { times.indices.contains(index) ? times[index] : .now },
                                set: { time in
                                    var updated = store.parentReminderTimes
                                    guard updated.indices.contains(index) else { return }
                                    updated[index] = time
                                    store.parentReminderTimes = updated
                                }
                            ), displayedComponents: .hourAndMinute)
                            .accessibilityIdentifier("setup.reminder.\(index)")
                        }.padding(.vertical, 12)
                        Divider().padding(.leading, 36)
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "square.and.pencil").foregroundStyle(.tint).frame(width: 24)
                        JournalReminderPicker()
                    }.padding(.vertical, 12)
                }.padding(.horizontal, 16).background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                    .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
                Text("You can change these any time in Profile.").font(.footnote).foregroundStyle(.secondary)
            }
        case .notifications:
            VStack(spacing: 0) {
                NotificationIllustration()
                heading("Turn on notifications", "", centered: true).padding(.top, 24)
                VStack(spacing: 15) {
                    OnboardingInfoRow(symbol: "calendar.badge.clock", title: "Recording reminders", detail: "Know when it's time for your child's next check.")
                    OnboardingInfoRow(symbol: "square.and.pencil", title: "Nightly journal", detail: "Get reminded when it's time to complete \(store.child.firstName)'s daily journal.")
                }.padding(20).background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                    .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
                    .padding(.top, 12)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if page == .profile {
            Label(ClinicLinkCopy.privacy, systemImage: "lock")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if page == .overview {
            Text("By tapping Agree, you allow Baymo to keep your child's heart data on this phone.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        Button(action: next) {
            Text(actionTitle).frame(maxWidth: .infinity)
        }
        .wideProminentButton()
        .disabled((page == .profile && (doctorCode.count != 6 || linkModel.phase == .connecting))
                  || requestingNotifications)
        .accessibilityIdentifier("setup.continue")
        if page == .notifications {
            Button {
                requestingNotifications = false
                store.preferences.remindersEnabled = false
                go(.reminders)
            } label: { Text("Not Now").frame(maxWidth: .infinity) }
                .wideButton().accessibilityIdentifier("setup.skipNotifications")
        }
    }

    private var privacyLink: some View {
        Button { showsPrivacy = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "doc.text").font(.title2).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Privacy Policy").foregroundStyle(.primary)
                    Text("Learn how your child's data is handled.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }.padding(16).background(Color.baymoSurface, in: .rect(cornerRadius: 20))
        }.buttonStyle(.plain).accessibilityIdentifier("setup.privacy")

    }

    private var reminderDescription: String {
        let name = store.child.firstName
        let count = store.parentReminderTimes.count
        if count == 1 {
            return "\(name)'s doctor asked for 1 check a day. Pick a time when \(name) is usually rested."
        }
        return "\(name)'s doctor asked for \(count) checks a day. Pick times when \(name) is usually rested."
    }

    private func reminderTitle(_ index: Int) -> String {
        ReminderDefaults.title(index, of: store.parentReminderTimes.count)
    }

    private var actionTitle: String {
        switch page {
        case .welcome: "Get Started"
        case .overview: "Agree & Continue"
        case .reminders: "Done"
        case .vest: "Continue"
        case .notifications: "Turn On Notifications"
        default: "Continue"
        }
    }

    private func next() {
        if page == .overview { store.preferences.privacyAcceptedAt = .now }
        if page == .profile {
            guard doctorCode.count == 6, linkModel.phase != .connecting else { return }
            if doctorCode == Self.demoCode || doctorCode == Self.onPhoneDemoCode {
                codeFocused = false
                invalidCode = false
                clinicLinked = false
                linkModel.stop()
                do { try store.enableSimulatorDemo() }
                catch { invalidCode = true; return }
                store.applyDemoProfile()
                store.preferences.onPhoneVestDemo = doctorCode == Self.onPhoneDemoCode
                if doctorCode == Self.onPhoneDemoCode { store.bluetoothVest.beginSimulatedPairing() }
            } else if store.isUITesting {
                invalidCode = true
                return
            } else {
                invalidCode = false
                linkModel.start(code: doctorCode, allowsNetwork: true)
                return
            }
        }
        if page == .notifications {
            requestingNotifications = true
            Task {
                let enabled = await ReminderScheduler.requestPermission()
                requestingNotifications = false
                // Permission is optional. A late reply must not reopen a step the parent left.
                guard page == .notifications else { return }
                store.preferences.remindersEnabled = enabled
                go(.reminders)
            }
        } else if page == .reminders {
            store.reminderTimes = ReminderDefaults.sorted(store.reminderTimes)
            if store.preferences.journalReminderMinutes == nil { store.preferences.journalReminderMinutes = 21 * 60 + 30 }
            if store.preferences.journalRemindersEnabled == nil { store.preferences.journalRemindersEnabled = true }
            store.completeSetup()
        } else if let index = Page.allCases.firstIndex(of: page), index + 1 < Page.allCases.count {
            go(Page.allCases[index + 1])
        }
    }

    private func back() {
        guard let index = Page.allCases.firstIndex(of: page), index > 0 else { return }
        go(Page.allCases[index - 1])
    }

    private func go(_ page: Page) { store.preferences.onboardingPage = page.rawValue }

    private func heading(_ title: String, _ subtitle: String, centered: Bool = false) -> some View {
        VStack(alignment: centered ? .center : .leading, spacing: 12) {
            Text(title).font(.title.bold()).foregroundStyle(.tint).accessibilityIdentifier("setup.title")
            if !subtitle.isEmpty { Text(subtitle).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }.frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            .multilineTextAlignment(centered ? .center : .leading)
    }

    private func profileRow(_ title: String, value: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(value).font(.body)
            }
            Spacer()
        }
    }
}

struct OnboardingInfoRow: View {
    let symbol: String
    let title: String
    let detail: String
    var body: some View {
        HStack(alignment: .center, spacing: 15) {
            Image(systemName: symbol).font(.system(size: 21, weight: .regular)).foregroundStyle(Color.accentColor.opacity(0.7))
                .frame(width: 30, height: 27).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(Color(light: 0x564F65, dark: 0xBFB8CD)).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The designer's Baymo notification artwork, cropped by layout to the illustrated part of the phone.
private struct NotificationIllustration: View {
    var body: some View {
        BaymoIllustration(name: "NotificationPhone", height: 586.462)
            .frame(width: 309, height: 324, alignment: .top)
            .clipped()
            .clipShape(IllustrationBottomCurve(depth: 26))
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}
