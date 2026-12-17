import SwiftUI

/// First clinic visit on the parent's phone: language, then the doctor sets up the child,
/// then the nurse pairs the vest and does a practice recording, then reminders.
struct ClinicSetupFlowView: View {
    enum Step: Hashable {
        case handToDoctor
        case doctorPIN
        case childDetails
        case baseline
        case schedule
        case handToNurse
        case summary
        case notifications
    }

    @Environment(DemoStore.self) private var store
    @State private var path: [Step] = []
    @State private var showFacilitator = false

    var body: some View {
        NavigationStack(path: $path) {
            LanguageStep(showFacilitator: $showFacilitator) { path.append(.handToDoctor) }
                .navigationDestination(for: Step.self) { step in
                    destination(for: step)
                }
        }
        .sheet(isPresented: $showFacilitator) { FacilitatorPanel() }
    }

    @ViewBuilder
    private func destination(for step: Step) -> some View {
        switch step {
        case .handToDoctor:
            HandOverView(
                symbol: "stethoscope",
                title: "Please hand the phone to the doctor",
                message: "The next steps set up the app for your child. They're for the care team.",
                buttonTitle: "I'm the doctor",
                buttonIdentifier: "setup.imDoctor"
            ) { path.append(.doctorPIN) }
        case .doctorPIN:
            ScrollView {
                PINPadView { path.append(.childDetails) }
            }
            .screenBackground()
            .navigationTitle("Clinic PIN")
            .navigationBarTitleDisplayMode(.inline)
        case .childDetails:
            Form { ChildDetailsFields() }
                .navigationTitle("Child's profile")
                .navigationBarTitleDisplayMode(.inline)
                .actionBar {
                    continueButton(disabled: store.child.name.trimmingCharacters(in: .whitespaces).isEmpty) {
                        path.append(.baseline)
                    }
                }
        case .baseline:
            BaselineRecorderView(useTitle: "Use as baseline") { baseline in
                if let baseline {
                    store.baseline = baseline
                    path.append(.schedule)
                }
            }
            .navigationTitle("Baseline ECG")
            .navigationBarTitleDisplayMode(.inline)
        case .schedule:
            SchedulePlanStep { path.append(.handToNurse) }
        case .handToNurse:
            NurseStep { path.append(.summary) }
        case .summary:
            SummaryStep { path.append(.notifications) }
        case .notifications:
            NotificationsStep {
                store.completeSetup()
            }
        }
    }

    private func continueButton(disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Continue").frame(maxWidth: .infinity)
        }
        .wideProminentButton()
        .disabled(disabled)
        .accessibilityIdentifier("setup.continue")
    }
}

private struct LanguageStep: View {
    @Environment(DemoStore.self) private var store
    @Binding var showFacilitator: Bool
    let onContinue: () -> Void

    var body: some View {
        List {
            if store.storageProblem != nil {
                Section {
                    StorageProblemBanner()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "heart.text.square.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.tint)
                    Text("Welcome")
                        .font(.largeTitle.bold())
                        .accessibilityIdentifier("setup.title")
                        // Prototype only: hidden entry to the facilitator panel.
                        .onLongPressGesture(minimumDuration: 1) { showFacilitator = true }
                    Text("A nurse or doctor will help you set up the app.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
            }
            Section("Choose a language") {
                LanguageList()
            }
        }
        .actionBar {
            Button(action: onContinue) {
                Text("Continue").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("setup.continue")
        }
    }
}

/// The nurse pairs the vest and does a practice recording with the parent.
private struct NurseStep: View {
    @Environment(DemoStore.self) private var store
    let onContinue: () -> Void

    private enum Phase {
        case intro, pairing, paired, practiceDone
    }

    @State private var phase = Phase.intro
    @State private var showPractice = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: icon)
                    .font(.system(size: 72))
                    .foregroundStyle(phase == .practiceDone || phase == .paired ? AnyShapeStyle(.green) : AnyShapeStyle(.tint))
                    .padding(.top, 60)
                    .contentTransition(.symbolEffect(.replace))
                title
                    .font(.largeTitle.bold())
                message
                    .font(.title3)
                    .foregroundStyle(.secondary)
                if phase == .pairing {
                    ProgressView()
                        .controlSize(.large)
                }
            }
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle("Vest and practice")
        .navigationBarTitleDisplayMode(.inline)
        .actionBar { actions }
        .fullScreenCover(isPresented: $showPractice) {
            RecordingFlowView(isPractice: true) {
                withAnimation { phase = .practiceDone }
            }
        }
    }

    private var icon: String {
        switch phase {
        case .intro: "person.2.fill"
        case .pairing: "antenna.radiowaves.left.and.right"
        case .paired, .practiceDone: "checkmark.circle.fill"
        }
    }

    private var title: Text {
        switch phase {
        case .intro: Text("Please hand the phone to the nurse")
        case .pairing: Text("Looking for the vest…")
        case .paired: Text("Vest paired")
        case .practiceDone: Text("Practice done")
        }
    }

    private var message: Text {
        switch phase {
        case .intro: Text("Pair the vest, then do a practice recording together with the parent.")
        case .pairing: Text("Switch the vest on and keep it close to the phone.")
        case .paired: Text("Now do a practice recording together. Nothing is saved and there's no result.")
        case .practiceDone: Text("The parent has seen how a recording works.")
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch phase {
        case .intro:
            Button {
                pair()
            } label: {
                Text("Pair the vest").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("setup.pairVest")
        case .pairing:
            EmptyView()
        case .paired:
            Button {
                showPractice = true
            } label: {
                Text("Start practice recording").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("setup.startPractice")
            Button(action: onContinue) {
                Text("Skip practice").frame(maxWidth: .infinity)
            }
            .wideButton()
            .accessibilityIdentifier("setup.skipPractice")
        case .practiceDone:
            Button(action: onContinue) {
                Text("Continue").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("setup.continue")
        }
    }

    private func pair() {
        withAnimation { phase = .pairing }
        Task {
            try? await Task.sleep(for: store.stepDelay * 2)
            withAnimation { phase = .paired }
        }
    }
}

/// What the parent needs to know, before reminders are turned on.
private struct SummaryStep: View {
    @Environment(DemoStore.self) private var store
    let onContinue: () -> Void

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "person.text.rectangle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.tint)
                    Text("\(store.child.firstName)'s plan")
                        .font(.largeTitle.bold())
                    Text("Set up by your doctor. You can see it any time in Profile.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                LabeledContent("Child", value: store.child.name)
                LabeledContent("Recordings", value: store.plan.summary)
                LabeledContent("Position", value: store.plan.position.title)
                LabeledContent("Care team") {
                    VStack(alignment: .trailing) {
                        Text(store.child.careTeamName)
                        Text(store.child.careTeamPhone)
                    }
                }
            }
            Section {
                Label("If \(store.child.firstName) is visibly unwell, open Emergency help. It's on every screen.", systemImage: "sos")
                    .foregroundStyle(.red)
            }
        }
        .navigationTitle("Plan")
        .navigationBarTitleDisplayMode(.inline)
        .actionBar {
            Button(action: onContinue) {
                Text("Continue").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("setup.continue")
        }
    }
}

private struct SchedulePlanStep: View {
    @Environment(DemoStore.self) private var store
    @State private var draft: PlanDraft?
    let onContinue: () -> Void

    var body: some View {
        let binding = Binding(
            // The first visit is today, so the next one is ahead of it.
            get: { draft ?? PlanDraft(plan: store.plan, nextVisit: PlanDraft.until(nextVisit: store.nextVisit, startingNewVisit: true)) },
            set: { draft = $0 }
        )
        Form { RecordingPlanForm(draft: binding) }
            .navigationTitle("Recording plan")
            .navigationBarTitleDisplayMode(.inline)
            .actionBar {
                Button {
                    store.adoptPlan(binding.wrappedValue.plan(effectiveFrom: .now))
                    onContinue()
                } label: {
                    Text("Continue").frame(maxWidth: .infinity)
                }
                .wideProminentButton()
                .disabled(!binding.wrappedValue.canSave)
                .accessibilityIdentifier("setup.continue")
            }
    }
}

private struct NotificationsStep: View {
    @Environment(DemoStore.self) private var store
    let onFinish: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.tint)
                    .padding(.top, 60)
                Text("Turn on reminders")
                    .font(.largeTitle.bold())
                Text("We'll remind you at \(times) to record. You can snooze a reminder for 15 minutes.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                if store.plan.timing == .atRest {
                    ReminderPickers()
                        .card()
                }
            }
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .actionBar {
            Button {
                Task {
                    if !store.isUITesting, await ReminderScheduler.requestPermission() {
                        store.rescheduleReminders()
                    }
                    onFinish()
                }
            } label: {
                Text("Allow notifications").frame(maxWidth: .infinity)
            }
            .wideProminentButton()
            .accessibilityIdentifier("setup.allowNotifications")
            Button(action: onFinish) {
                Text("Not now").frame(maxWidth: .infinity)
            }
            .wideButton()
        }
    }

    private var times: String {
        ReminderScheduler.dailyTimes(for: store.plan, reminderTimes: store.reminderTimes)
            .map { $0.formatted(date: .omitted, time: .shortened) }
            .formatted(.list(type: .and))
    }
}
