import SwiftUI

struct ActivityRepeatPicker: View {
    @Binding var repetition: ActivityRepeat?
    @State private var showsCustom = false
    @State private var custom = ActivityRepeat(frequency: .daily)

    var body: some View {
        BaymoFormCard {
            Menu {
                Button("Never") { repetition = nil }
                ForEach(ActivityRepeat.Frequency.allCases) { frequency in
                    Button(ActivityRepeat(frequency: frequency).title) { repetition = ActivityRepeat(frequency: frequency) }
                    if frequency == .weekly {
                        Button("Every 2 weeks") { repetition = ActivityRepeat(frequency: .weekly, interval: 2) }
                    }
                }
                Button("Custom…") { custom = repetition ?? ActivityRepeat(frequency: .daily); showsCustom = true }
            } label: {
                HStack {
                    Label("Repeat", systemImage: "repeat").foregroundStyle(.primary)
                    Spacer()
                    Text(repetition?.title ?? "Never")
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }.frame(minHeight: 28)
            }.accessibilityIdentifier("activity.repeat")
            if repetition != nil {
                Text("A draft will appear on each matching day. Review and save it to log what actually happened.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showsCustom) {
            NavigationStack {
                Form {
                    Picker("Frequency", selection: $custom.frequency) {
                        ForEach(ActivityRepeat.Frequency.allCases) { Text($0.title).tag($0) }
                    }
                    Stepper("Every \(custom.interval) \(custom.frequency.unit(for: custom.interval))", value: $custom.interval, in: 1...30)
                }
                .navigationTitle("Custom repeat").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showsCustom = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { repetition = custom; showsCustom = false }.accessibilityIdentifier("activity.repeatDone")
                    }
                }
            }.presentationDetents([.medium])
        }
    }
}
