import SwiftUI
import PhotosUI
import ImageIO

/// The facilitator panel and team tools only: in the real app the doctor sets the child's details.
struct ProfileEditor: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = DemoData.blankChild
    @State private var loaded = false
    @State private var selection: PhotosPickerItem?
    @State private var photoError: String?
    @State private var loadingPhoto = false

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    ChildAvatar(photo: draft.photo, size: 112)
                    PhotosPicker(selection: $selection, matching: .images) {
                        Text(loadingPhoto ? "Loading photo…" : "Change picture")
                    }
                    if draft.photo != nil { Button("Remove picture", role: .destructive) { draft.photo = nil } }
                    if let photoError { Text(photoError).font(.footnote).foregroundStyle(.red) }
                }.frame(maxWidth: .infinity).padding(.vertical)
                    .listRowBackground(Color.clear)
            }
            Section("Child's details") {
                TextField("Name", text: $draft.name).textContentType(.name).accessibilityIdentifier("profile.name")
                DatePicker("Birthdate", selection: $draft.birthDate, in: ...Date.now, displayedComponents: .date)
                LabeledContent("Height, cm") {
                    TextField("Optional", value: $draft.heightCM, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                LabeledContent("Weight, kg") {
                    TextField("Optional", value: $draft.weightKG, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
            }
        }
        .screenBackground().navigationTitle("Edit profile").navigationBarTitleDisplayMode(.inline)
        .actionBar {
            Button {
                draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                store.child = draft
                dismiss()
            } label: { Text("Save profile").frame(maxWidth: .infinity) }
            .wideProminentButton().accessibilityIdentifier("profile.save")
            .disabled(loadingPhoto || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      || [draft.heightCM, draft.weightKG].compactMap { $0 }.contains { !$0.isFinite || $0 <= 0 })
        }
        .onAppear { if !loaded { draft = store.child; loaded = true } }
        .task(id: selection) {
            guard let selection else { return }
            loadingPhoto = true
            defer { loadingPhoto = false }
            do {
                guard let data = try await selection.loadTransferable(type: Data.self),
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 512
                      ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
                guard !Task.isCancelled else { return }
                draft.photo = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.85)
                photoError = nil
            } catch {
                if !Task.isCancelled { photoError = "Couldn't load this picture. Please choose another." }
            }
        }
    }
}

struct LocalPlanEditor: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PlanDraft
    init(plan: RecordingPlan, nextVisit: Date) {
        _draft = State(initialValue: PlanDraft(plan: plan, nextVisit: PlanDraft.until(nextVisit: nextVisit, startingNewVisit: false)))
    }
    var body: some View {
        Form {
            Section { Text("Enter the schedule agreed with your care team. The test recording duration is set separately.").font(.subheadline) }
            RecordingPlanForm(draft: $draft)
        }
        .screenBackground().navigationTitle("Recording plan").navigationBarTitleDisplayMode(.inline)
        .actionBar {
            Button { store.adoptPlan(draft.plan(effectiveFrom: .now)); dismiss() } label: {
                Text("Save plan").frame(maxWidth: .infinity)
            }.wideProminentButton().disabled(!draft.canSave)
        }
    }
}

struct CareContactsView: View {
    @Environment(DemoStore.self) private var store
    var body: some View {
        @Bindable var store = store
        Form {
            Section("Care team") {
                TextField("Doctor name (optional)", text: Binding(get: { store.preferences.careDoctorName ?? "" }, set: { store.preferences.careDoctorName = $0 }))
                    .disabled(store.preferences.isClinicLinked)
                TextField("Hospital or doctor", text: $store.child.careTeamName)
                    .disabled(store.preferences.isClinicLinked)
                TextField("Phone number", text: $store.child.careTeamPhone).keyboardType(.phonePad)
            }
            Section("Emergency contact") {
                TextField("Name", text: $store.preferences.emergencyContactName)
                TextField("Phone number", text: $store.preferences.emergencyContactPhone).keyboardType(.phonePad)
            }
            Section { Text("Changes are saved as you type. These contacts are stored on this phone.").font(.footnote).foregroundStyle(.secondary) }
        }
        .screenBackground().navigationTitle("Care team & contacts").navigationBarTitleDisplayMode(.inline)
    }
}

struct CareContactsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            CareContactsView().toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct RecordingSettingsView: View {
    @Environment(DemoStore.self) private var store
    @State private var demoError: String?
    var body: some View {
        @Bindable var store = store
        Form {
            Section("Default source") {
                Picker("Source", selection: $store.preferredDevice) {
                    Text("ECG vest").tag(RecordingDevice.vest)
                    Text("Import CSV file").tag(RecordingDevice.otherDevice)
                }.pickerStyle(.inline)
            }
            Section("Vest source") { VestSourcePicker() }
            if !store.preferences.isClinicLinked {
                Section("Simulator demo") {
                    if store.allowsSimulatorDemo {
                        Label("Demo baseline ready", systemImage: "checkmark.circle")
                        Toggle("Use simulator demo results", isOn: Binding(
                            get: { store.allowsSimulatorDemo },
                            set: { store.preferences.simulatorDemoEnabled = $0 }))
                    } else {
                        Button("Enable demo baseline & results") {
                            do { try store.enableSimulatorDemo(); demoError = nil }
                            catch { demoError = error.localizedDescription }
                        }.accessibilityIdentifier("settings.enableSimulatorDemo")
                    }
                    if let demoError { Text(demoError).foregroundStyle(.red) }
                    Text("Choose Demo result in Vest Simulator before recording. These are scripted test outcomes, not ML analysis. Existing patient baselines are kept.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section {
                Picker("Duration", selection: $store.preferences.testRecordingSeconds) {
                    Text("30 seconds").tag(30)
                    Text("1 minute").tag(60)
                    Text("5 minutes").tag(300)
                }
            } header: { Text("Test recording") } footer: {
                Text(store.analysisEngine == nil
                     ? "Test recordings are labelled in History. Connect Vest Simulator on another phone. Automatic ECG analysis is not connected."
                     : "Test recordings are labelled in History. Connect Vest Simulator on another phone. Saved ECGs can be compared with the selected baseline.")
            }
        }
        .screenBackground().navigationTitle("Recording source").navigationBarTitleDisplayMode(.inline)
    }
}

struct PrivacyDataView: View {
    @Environment(DemoStore.self) private var store
    @State private var deleting = false
    @State private var exporting = false
    @State private var exportURL: URL?
    @State private var error: String?

    var body: some View {
        List {
            Section {
                NavigationLink("How your data is used") { TermsView() }
                LabeledContent("ECG recordings", value: "\(store.recordings.count)")
                LabeledContent("Baseline versions", value: "\(store.baselineVersions.count)")
                LabeledContent("Analysis attempts", value: "\(store.analysisAttempts.count)")
                LabeledContent("Journal & symptom entries", value: "\(store.diary.count)")
            }
            Section {
                Button {
                    exporting = true
                    Task {
                        do { exportURL = try await store.exportArchive(); error = nil }
                        catch { self.error = error.localizedDescription }
                        exporting = false
                    }
                } label: { Label(exporting ? "Preparing export…" : "Export all data", systemImage: "square.and.arrow.up") }
                    .disabled(exporting).accessibilityIdentifier("data.export")
                if let exportURL { ShareLink("Share data archive", item: exportURL).accessibilityIdentifier("data.share") }
                if let error { Text(error).foregroundStyle(.red) }
            } footer: {
                Text("Includes the profile, settings, all baseline versions, analysis attempts, original ECG signals, symptoms and journal. The clinic PIN is not included.")
            }
            Section {
                Button("Delete all data", systemImage: "trash", role: .destructive) { deleting = true }
                    .disabled(exporting)
                    .accessibilityIdentifier("data.deleteAll")
            } footer: { Text("This removes saved data from Baymo and starts setup again. Exported copies are not removed.") }
        }
        .screenBackground().navigationTitle("Privacy & data").navigationBarTitleDisplayMode(.inline)
        .alert("Delete all data from this phone?", isPresented: $deleting) {
            Button("Delete all data", role: .destructive) {
                Task {
                    do { try await LocalDataDeletion.perform(in: store) }
                    catch { self.error = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The child's profile, ECG recordings, baseline versions, analysis attempts, journal, settings and clinic PIN will be removed. This cannot be undone.") }
    }
}
