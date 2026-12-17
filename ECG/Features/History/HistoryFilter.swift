import Foundation

nonisolated enum HistoryFilter: String, CaseIterable, Identifiable {
    case all, ecg, journal, symptoms
    var id: Self { self }
    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .ecg: "ECG"
        case .journal: String(localized: "Journal")
        case .symptoms: String(localized: "Symptoms")
        }
    }
    func includes(_ item: TimelineItem) -> Bool {
        switch (self, item) {
        case (.all, _): true
        case (.ecg, .check), (.ecg, .extra): true
        case (.journal, .diary(let entry)): entry.kind != .symptom
        case (.symptoms, .diary(let entry)): entry.kind == .symptom || !entry.signs.isEmpty
        default: false
        }
    }
}
