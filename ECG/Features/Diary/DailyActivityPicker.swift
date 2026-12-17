import SwiftUI

/// Activity catalog with a compact logging sheet and a custom-activity editor.
struct DailyActivityPicker: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let day: Date
    @State private var editing: Selection?
    @State private var addingCustom = false
    @State private var customToLog: String?

    private struct Selection: Identifiable {
        let id = UUID()
        let title: String
        var entry: DiaryEntry?
    }
    static let groups: [(title: String, activities: [String])] = [
        ("Daytime", ["Wake up", "Breakfast", "School", "Morning sunlight", "Snack", "Lunch", "Homework",
                     "Play outside", "Sport", "Run", "Swim", "Bike ride", "Nap", "Music Lesson"]),
        ("Nighttime", ["Dinner", "Bath", "Reading", "Screen time", "Sleep"]),
        ("Other", ["Medicine"])
    ]
    static var titles: [String] { groups.flatMap(\.activities) }
    private var groups: [(title: String, activities: [String])] {
        Self.groups.map { group in
            (group.title, (group.activities + (group.title == "Other" ? store.preferences.savedCustomActivities : []))
                .filter { !(store.preferences.hiddenActivities ?? []).contains($0) })
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(groups, id: \.title) { group in
                    if !group.activities.isEmpty {
                        Section {
                            ForEach(group.activities, id: \.self) { title in
                                activityRow(title)
                                    // Each activity is its own box, with space around it.
                                    .listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 20))
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                                    .swipeActions {
                                        Button("Remove from List", role: .destructive) {
                                            store.preferences.hiddenActivities = (store.preferences.hiddenActivities ?? []) + [title]
                                        }
                                    }
                            }
                        } header: {
                            Text(group.title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                .textCase(nil)
                                .padding(.horizontal, 4)
                        }
                        .listSectionSeparator(.hidden)
                    }
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(12)
            // A clean edge above Done, so the boxes never peek through behind the button.
            .scrollEdgeEffectStyle(.hard, for: .bottom)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Log activity").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("activityChoices.close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add New Activity", systemImage: "plus") { addingCustom = true }
                        .accessibilityIdentifier("journal.customActivity")
                }
            }
            .actionBar {
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }
                    .wideProminentButton().accessibilityIdentifier("activityChoices.done")
            }
            .sheet(isPresented: $addingCustom, onDismiss: {
                if let title = customToLog { editing = Selection(title: title); customToLog = nil }
            }) {
                NewActivityNameSheet { title in
                    customToLog = title
                    addingCustom = false
                }
            }
            .sheet(item: $editing) { selection in
                ActivityEditor(entry: selection.entry, title: selection.title, day: day)
            }
        }
    }

    /// A box per activity: tinted symbol and name. Once logged today: a mint box, the time, and the note
    /// underneath, so the parent sees what they wrote. A day holds one of each, so tapping a logged
    /// activity opens that entry to change it.
    private func activityRow(_ title: String) -> some View {
        let entry = store.sameDayActivity(title, on: day)
        let selected = entry != nil
        return Button {
            editing = Selection(title: title, entry: entry)
        } label: {
            HStack(alignment: entry?.text.isEmpty == false ? .top : .center, spacing: 14) {
                // The activity keeps its own icon; the mint box and the time show it's logged.
                Image(systemName: activitySymbol(title))
                    .font(.title3).foregroundStyle(.tint).frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body).foregroundStyle(.primary)
                    if let note = entry?.text, !note.isEmpty {
                        Text(note).font(.subheadline).foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .accessibilityIdentifier("activityChoice.\(title).note")
                    }
                }
                Spacer(minLength: 4)
                if let entry {
                    Text(entry.startedAt, format: .dateTime.hour().minute())
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, entry?.text.isEmpty == false ? 14 : 0)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(selected ? Color.baymoSurface : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 1) }
            }
            .contentShape(.rect)
        }.buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint(selected ? "Logged today. Opens it to change the time or note." : "Logs this activity")
            .accessibilityIdentifier("activityChoice.\(title)")
    }
}


private struct NewActivityNameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    let onAdd: (String) -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("Activity Name").font(.footnote)
                TextField("Write down the activity here.", text: $title)
                    .accessibilityIdentifier("activity.title")
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.baymoBackground, in: .rect(cornerRadius: 24))
            .padding(20)
            .frame(maxHeight: .infinity, alignment: .top)
            .background { BaymoJournalBackground() }
            .navigationTitle("Add new activity").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .actionBar {
                Button {
                    let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    onAdd(name.isEmpty ? String(localized: "Activity") : name)
                } label: { Text("Add").frame(maxWidth: .infinity) }
                    .wideProminentButton().accessibilityIdentifier("activity.addCustom")
            }
        }.presentationDetents([.height(270), .medium]).presentationDragIndicator(.visible)
    }
}
