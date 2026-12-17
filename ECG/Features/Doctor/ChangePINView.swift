import SwiftUI

struct ChangePINView: View {
    @Environment(DemoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var currentPIN = ""
    @State private var newPIN = ""
    @State private var confirmPIN = ""
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                SecureField("Current PIN", text: $currentPIN)
                SecureField("New PIN (4 digits)", text: $newPIN)
                SecureField("Confirm new PIN", text: $confirmPIN)
            }
            .keyboardType(.numberPad)
            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                }
            }
            Section {
                Button("Save new PIN", action: save)
            }
        }
        .navigationTitle("Change PIN")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func save() {
        guard currentPIN == store.doctorPIN else {
            errorMessage = String(localized: "The current PIN is wrong.")
            return
        }
        guard newPIN.count == 4, newPIN.allSatisfy(\.isNumber) else {
            errorMessage = String(localized: "The new PIN must be 4 digits.")
            return
        }
        guard newPIN == confirmPIN else {
            errorMessage = String(localized: "The new PINs don't match.")
            return
        }
        store.doctorPIN = newPIN
        dismiss()
    }
}
