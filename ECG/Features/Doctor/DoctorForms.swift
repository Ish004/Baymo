import SwiftUI

/// The child's details, filled in by the doctor. Used in set-up and in doctor access.
struct ChildDetailsFields: View {
    @Environment(DemoStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Section("Child") {
            TextField("Child's full name", text: $store.child.name)
                .textContentType(.name)
                .accessibilityIdentifier("setup.childName")
            DatePicker("Date of birth", selection: $store.child.birthDate, displayedComponents: .date)
            Picker("Heart condition", selection: $store.child.condition) {
                Section("Rhythm problems") {
                    ForEach(HeartCondition.rhythmProblems) { condition in
                        Text(condition.title).tag(condition)
                    }
                }
                Section("Heart conditions with a rhythm risk") {
                    ForEach(HeartCondition.withRhythmRisk) { condition in
                        Text(condition.title).tag(condition)
                    }
                }
            }
        }
        Section {
            TextField("Hospital or clinic", text: $store.child.careTeamName)
            TextField("Phone", text: $store.child.careTeamPhone)
                .keyboardType(.phonePad)
        } header: {
            Text("Care team")
        } footer: {
            Text("Parents call this number from the result and Emergency screens.")
        }
    }
}

/// The doctor's recording plan: which days, how often, when, until, how long and in which position.
struct RecordingPlanForm: View {
    @Binding var draft: PlanDraft

    var body: some View {
        Section("Days") {
            Picker("Days", selection: $draft.rule) {
                ForEach(PlanDraft.DayRule.allCases, id: \.self) { rule in
                    Text(title(of: rule)).tag(rule)
                }
            }
            if draft.rule == .someWeekdays {
                // Monday first.
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { weekday in
                    Toggle(Calendar.current.weekdaySymbols[weekday - 1], isOn: Binding(
                        get: { draft.weekdays.contains(weekday) },
                        set: { isOn in
                            if isOn { draft.weekdays.insert(weekday) } else { draft.weekdays.remove(weekday) }
                        }
                    ))
                }
            }
            if draft.rule == .timesPerWeek {
                CountField(title: "Times a week", value: $draft.timesPerWeek)
            }
            if draft.rule == .timesPerMonth {
                CountField(title: "Times a month", value: $draft.timesPerMonth)
            }
            if !draft.rule.isBlock {
                Stepper(value: $draft.perDay, in: 1...3) {
                    LabeledContent("Recordings a day", value: draft.perDay, format: .number)
                }
            }
        }
        if !draft.rule.isBlock {
            Section {
                Picker("When", selection: $draft.atSetTimes) {
                    Text("At rest, any time of day").tag(false)
                    Text("At set times").tag(true)
                }
                .pickerStyle(.inline)
                .labelsHidden()
                if draft.atSetTimes {
                    ForEach(draft.setTimes.indices, id: \.self) { index in
                        DatePicker("Recording \(index + 1)", selection: $draft.setTimes[index], displayedComponents: .hourAndMinute)
                    }
                }
            } header: {
                Text("When")
            } footer: {
                Text("Parents get a reminder at each time.")
            }
        }
        Section {
            DatePicker("Until", selection: $draft.nextVisit, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
        } footer: {
            Text("Usually the next visit")
        }
        Section("Length") {
            Picker("Length", selection: $draft.durationMinutes) {
                ForEach([5, 10, 15], id: \.self) { minutes in
                    Text("\(minutes) min").tag(minutes)
                }
            }
            .pickerStyle(.segmented)
        }
        Section("Position") {
            Picker("Position", selection: $draft.position) {
                ForEach(RecordingPosition.allCases) { position in
                    Label(position.title, systemImage: position.symbol).tag(position)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    private func title(of rule: PlanDraft.DayRule) -> String {
        switch rule {
        case .everyDay: String(localized: "Every day")
        case .everyOtherDay: String(localized: "Every other day")
        case .someWeekdays: String(localized: "Some days of the week")
        case .timesPerWeek: String(localized: "A number of times a week")
        case .timesPerMonth: String(localized: "A number of times a month")
        }
    }
}

struct ChildDetailsEditView: View {
    var body: some View {
        Form { ChildDetailsFields() }
            .navigationTitle("Child's details")
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// Edits the plan and saves it as a new version from today.
struct RecordingPlanEditView: View {
    @Environment(DemoStore.self) private var store
    /// Opened by "Start a new visit": a next visit of today or earlier gives way to one 14 days ahead.
    var startsNewVisit = false

    var body: some View {
        let until = PlanDraft.until(nextVisit: store.nextVisit, startingNewVisit: startsNewVisit)
        Editor(initial: PlanDraft(plan: store.plan, nextVisit: until))
    }

    private struct Editor: View {
        @Environment(DemoStore.self) private var store
        @Environment(\.dismiss) private var dismiss
        @State private var draft: PlanDraft

        init(initial: PlanDraft) {
            _draft = State(initialValue: initial)
        }

        var body: some View {
            Form { RecordingPlanForm(draft: $draft) }
                .navigationTitle("Recording plan")
                .navigationBarTitleDisplayMode(.inline)
                .actionBar {
                    Button {
                        store.adoptPlan(draft.plan(effectiveFrom: .now))
                        dismiss()
                    } label: {
                        Text("Save").frame(maxWidth: .infinity)
                    }
                    .wideProminentButton()
                    .disabled(!draft.canSave)
                    .accessibilityIdentifier("doctor.savePlan")
                }
        }
    }
}


/// A number the doctor types, any whole number from 1 up.
private struct CountField: View {
    let title: LocalizedStringKey
    @Binding var value: Int

    var body: some View {
        LabeledContent(title) {
            TextField(title, value: Binding(get: { value }, set: { value = max(1, $0) }), format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
        }
    }
}
