import SwiftUI

/// The parent's Profile: an inset grouped list, like Settings and Health.
/// What the doctor sets (the child's details and the schedule) is shown locked. Team tools live in the facilitator panel.
struct ProfileView: View {
    @Environment(DemoStore.self) private var store
    @State private var confirmsDelete = false
    @State private var deletionError: String?
    @State private var showsLink = false
    @State private var showsSync = false
    @State private var showsFacilitator = false

    private var name: String { store.child.firstName }

    var body: some View {
        List {
            Section {
                row("Heart condition", value: store.preferences.conditionTitle(fallback: store.child.condition.title), symbol: "heart")
                if let doctor = store.preferences.clinicDoctorName, !doctor.isEmpty {
                    row("Doctor", value: doctor, symbol: "stethoscope")
                }
                if !store.child.careTeamName.isEmpty {
                    row("Hospital", value: store.child.careTeamName, symbol: "cross.case")
                }
            } header: {
                lockedHeader("About \(name)")
            } footer: {
                Text("Set by \(name)'s doctor at the clinic.")
            }
            Section {
                row("How often", value: frequency, symbol: "calendar")
                row("Each check", value: String(localized: "About \(store.plan.durationMinutes) min"), symbol: "clock")
            } header: {
                lockedHeader("ECG Schedule")
            } footer: {
                Text("Only \(name)'s doctor can change the schedule.")
            }
            Section {
                ReminderPickers(showsSymbols: true)
                Label { JournalReminderPicker() } icon: { Image(systemName: "square.and.pencil").foregroundStyle(.tint) }
            } header: {
                Text("Reminders")
            } footer: {
                Text("Pick times when \(name) is usually rested.")
            }
            Section {
                Toggle(isOn: Binding(get: { store.preferences.darkMode == true },
                                     set: { store.preferences.darkMode = $0 })) {
                    Label { Text("Dark Mode") } icon: { Image(systemName: "moon").foregroundStyle(.tint) }
                }
                .accessibilityIdentifier("profile.darkMode")
            } header: {
                Text("Appearance")
            } footer: {
                Text("Baymo stays light unless you turn this on.")
            }
            Section("Help") {
                NavigationLink { VestHelpView() } label: {
                    Label { Text("How to put on the vest") } icon: { Image(systemName: "tshirt").foregroundStyle(.tint) }
                }
                NavigationLink { TermsView() } label: {
                    Label { Text("Privacy Policy") } icon: { Image(systemName: "hand.raised").foregroundStyle(.tint) }
                }
            }
            if store.showsTeamTools {
                Section {
                    NavigationLink { ProfileEditor() } label: { Label("Edit profile", systemImage: "person.crop.circle") }
                        .accessibilityIdentifier("profile.edit")
                    NavigationLink { LocalPlanEditor(plan: store.plan, nextVisit: store.nextVisit) } label: { Label("Recording plan", systemImage: "calendar") }
                    Button { showsLink = true } label: {
                        Label { Text("Link phone").foregroundStyle(.primary) } icon: { Image(systemName: "link") }
                    }
                        .accessibilityIdentifier("profile.link")
                    NavigationLink { RecordingSettingsView() } label: { Label("Recording source", systemImage: "sensor.tag.radiowaves.forward") }
                    NavigationLink { PatientBaselineView() } label: { Label("Patient baseline", systemImage: "waveform.path.ecg.rectangle") }
                        .accessibilityIdentifier("profile.baseline")
                    NavigationLink { AnalysisLibraryView() } label: { Label("Saved ECG analysis", systemImage: "arrow.clockwise") }
                        .accessibilityIdentifier("profile.analysis")
                    NavigationLink { PrivacyDataView() } label: { Label("Export data", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("profile.data")
                } header: {
                    Text("Team tools")
                } footer: {
                    Text("For testing only. Parents don't see this section.")
                }
            }
            Section {
                Button(role: .destructive) { confirmsDelete = true } label: {
                    // The icon follows the destructive red, like the text, not the list's teal icons.
                    Label {
                        Text("Delete All Data")
                    } icon: {
                        Image(systemName: "trash").foregroundStyle(.red)
                    }
                }
                .accessibilityIdentifier("profile.startOver")
            } footer: {
                Text("\(name)'s data stays on this iPhone.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                    // Prototype only: hidden entry to the facilitator panel for the team.
                    .onLongPressGesture(minimumDuration: 1) { showsFacilitator = true }
                    .accessibilityIdentifier("profile.facilitator")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(store.child.name)
        .navigationSubtitle(Text("Born \(store.child.birthDate, format: .dateTime.day().month(.wide).year()) (\(store.child.age) years old)"))
        .navigationBarTitleDisplayMode(.large)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if store.preferences.isClinicLinked || store.allowsSimulatorDemo { showsSync = true } else { showsLink = true }
                } label: {
                    // Title and icon: the icon alone doesn't say what syncing does.
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text("Doctor Sync")
                    }
                    .foregroundStyle(.tint)
                }
                .accessibilityIdentifier("profile.sync")
            }
        }
        .sheet(isPresented: $showsLink) { LinkCodeSheet() }
        .sheet(isPresented: $showsSync) { SyncPhoneSheet() }
        .sheet(isPresented: $showsFacilitator) { FacilitatorPanel() }
        .alert("Data was not deleted", isPresented: Binding(get: { deletionError != nil }, set: { if !$0 { deletionError = nil } })) {
            Button("OK") { deletionError = nil }
        } message: { Text(deletionError ?? "") }
        .alert("Delete all data?", isPresented: $confirmsDelete) {
            Button("Delete All Data", role: .destructive) {
                Task {
                    do { try await LocalDataDeletion.perform(in: store) }
                    catch { deletionError = error.localizedDescription }
                }
            }
                .accessibilityIdentifier("profile.confirmStartOver")
            Button("Cancel", role: .cancel) { }
                .accessibilityIdentifier("profile.cancelStartOver")
        } message: {
            Text("This deletes \(name)'s profile, checks, symptoms and journal from this iPhone. It can't be undone.")
        }
    }

    /// "Twice a day" for the usual plan; the full summary for anything else.
    private var frequency: String {
        let plan = store.plan
        guard plan.days == .everyDay else { return plan.summary }
        switch plan.perDay {
        case 1: return String(localized: "Once a day")
        case 2: return String(localized: "Twice a day")
        default: return String(localized: "\(plan.perDay) times a day")
        }
    }

    private func lockedHeader(_ title: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: "lock.fill").imageScale(.small).accessibilityLabel("Locked")
        }
    }

    private func row(_ title: String, value: String, symbol: String) -> some View {
        LabeledContent {
            Text(value).multilineTextAlignment(.trailing)
        } label: {
            Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(.tint) }
        }
    }
}

/// One time picker per reminder, kept in time order. Named as in onboarding: "First check", "Second check".
/// The doctor sets the schedule; the parent picks the times.
struct ReminderPickers: View {
    @Environment(DemoStore.self) private var store
    var showsSymbols = false

    var body: some View {
        let times = store.parentReminderTimes
        ForEach(times.indices, id: \.self) { index in
            if showsSymbols {
                Label { picker(index, of: times) } icon: { Image(systemName: "bell").foregroundStyle(.tint) }
            } else {
                picker(index, of: times)
            }
        }
    }

    private func picker(_ index: Int, of times: [Date]) -> some View {
        DatePicker(ReminderDefaults.title(index, of: times.count), selection: Binding(
            get: { times.indices.contains(index) ? times[index] : .now },
            set: { time in
                var updated = store.parentReminderTimes
                guard updated.indices.contains(index) else { return }
                updated[index] = time
                store.parentReminderTimes = updated
            }
        ), displayedComponents: .hourAndMinute)
    }
}

/// The parent's reminder times. The doctor's set times can't be changed here.
struct ReminderTimesView: View {
    @Environment(DemoStore.self) private var store

    @State private var permissionDenied = false
    var body: some View {
        List {
            Section {
                Toggle("Reminder notifications", isOn: Binding(
                    get: { store.preferences.remindersEnabled },
                    set: { enabled in
                        if enabled {
                            Task {
                                let granted = await ReminderScheduler.requestPermission()
                                store.preferences.remindersEnabled = granted
                                permissionDenied = !granted
                            }
                        } else { store.preferences.remindersEnabled = false }
                    }
                ))
                if permissionDenied {
                    Text("Allow notifications for Baymo in iPhone Settings to receive reminders.").font(.footnote).foregroundStyle(.secondary)
                    Link("Open settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                }
            }
            Section {
                ReminderPickers()
            } footer: {
                Text("You get a reminder at each time, on the days \(store.child.firstName) is due to record.")
            }
            Section("Activity journal") {
                Toggle("Evening journal reminder", isOn: Binding(get: {
                    store.preferences.journalRemindersEnabled ?? (store.preferences.journalReminderMinutes != nil)
                }, set: { enabled in
                    store.preferences.journalRemindersEnabled = enabled
                    if enabled && store.preferences.journalReminderMinutes == nil { store.preferences.journalReminderMinutes = 1290 }
                }))
                JournalReminderPicker()
            }
        }
        .screenBackground()
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// English for now. Bahasa Indonesia appears once the texts are translated.
struct LanguageList: View {
    var body: some View {
        Label {
            Text("English")
        } icon: {
            Image(systemName: "checkmark").foregroundStyle(.tint)
        }
        .accessibilityAddTraits(.isSelected)
        LabeledContent {
            Text("Coming soon")
        } label: {
            Label {
                Text(verbatim: "Bahasa Indonesia")
            } icon: {
                Image(systemName: "checkmark").hidden()
            }
        }
        .foregroundStyle(.secondary)
    }
}

struct LanguageView: View {
    var body: some View {
        List {
            Section {
                LanguageList()
            } footer: {
                Text("Every screen will be available in Bahasa Indonesia.")
            }
        }
        .navigationTitle("Language")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TermsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Your child's privacy matters.").font(.title3.bold())
                Text("Last updated: 20 November 2026").font(.footnote).foregroundStyle(.secondary)
                Text("Baymo keeps your child's profile and heart checks on this iPhone. This policy describes what this version of the app does.")
                section("1. Information we collect", "Your child's profile from the doctor: name, date of birth, heart condition and schedule. ECG recordings from the vest, with their date, time and result. Symptoms, activities, medicines and notes you add. The vest's connection status and your app settings.")
                section("2. How we use it", "To compare each check with your child's hospital ECG, show results, keep your child's history and send the reminders you turn on. A result is not a diagnosis. Only your child's doctor can tell you what it means.")
                section("3. Sharing with your doctor", "When you enter the doctor's code, this iPhone connects directly to the clinic's computer nearby to receive your child's profile. When you sync, it sends checks, symptoms and journal entries the same way. Nothing goes through the internet or a server.")
                section("4. Voice notes", "Say It Instead uses Apple's speech recognition on this iPhone. Baymo doesn't keep the audio, only the text you confirm.")
                section("5. Deleting your data", "You can delete all of your child's data in Profile → Delete All Data. Data already sent to your child's doctor is kept by the clinic.")
                section("6. Children's privacy", "Baymo is for parents and carers of children aged 3 to 10. Parents manage their child's profile and decide what to share.")
                section("7. Questions", "If you have questions about your child's data, ask your child's doctor or the care team at the hospital.")
            }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).padding(30)
        }
        .background(Color.baymoBackground)
        .navigationTitle("Privacy Policy")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).bold()
            Text(body)
        }
    }
}

/// Shared by onboarding and Profile. Optional persisted values preserve old archives.
struct JournalReminderPicker: View {
    var title: String = "Log the day"
    @Environment(DemoStore.self) private var store
    var body: some View {
        DatePicker(title, selection: Binding(get: {
            let minutes = store.preferences.journalReminderMinutes ?? 21 * 60 + 30
            return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            store.preferences.journalReminderMinutes = (parts.hour ?? 21) * 60 + (parts.minute ?? 30)
            store.preferences.journalRemindersEnabled = true
        }), displayedComponents: .hourAndMinute)
        .accessibilityIdentifier("reminders.journalTime")
    }
}

/// How to put on the vest: the labelled vest, then five short steps.
/// [Needs RCBE check] Confirm the steps against the real vest.
struct VestHelpView: View {
    @Environment(DemoStore.self) private var store

    var body: some View {
        let name = store.child.firstName
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SensorDiagram(states: Dictionary(uniqueKeysWithValues: Electrode.allCases.map { ($0, CheckRowState.passed) }),
                              childName: name, height: 190, usesVestLocations: true, showsStatus: false)
                    .frame(maxWidth: 320).frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                    .shadow(color: .black.opacity(0.05), radius: 10, y: 4)
                    .accessibilityLabel("The vest has five electrodes: right arm, left arm, chest, right leg and left leg.")
                BaymoInstructionSteps(steps: [
                    ("1. Get the skin ready", "Make sure \(name)'s chest and tummy are clean and dry."),
                    ("2. Put the vest on", "It should sit close against the skin, not loose."),
                    ("3. Check the electrodes", "Each of the 5 electrodes should lie flat on the skin, as in the picture. Press each one down gently."),
                    ("4. Switch the vest on", "Keep your phone nearby. Baymo shows when the vest is connected."),
                    ("5. Get comfortable", "Start when \(name) is calm and rested, for example sitting down with a favourite show.")
                ])
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
                .shadow(color: .black.opacity(0.05), radius: 10, y: 4)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("How to put on the vest")
        .navigationBarTitleDisplayMode(.inline)
    }
}
