import SwiftUI

nonisolated enum DayCompletionState: Equatable {
    case none, complete, partial, changed, missed
    var label: LocalizedStringKey {
        switch self {
        case .complete: "All checks done"
        case .partial: "Some checks done"
        case .changed: "Change found"
        case .missed: "Missed"
        case .none: ""
        }
    }

    static func summarize(slots: [DaySlot], extras: [DaySlot], future: Bool) -> Self {
        guard !future else { return .none }
        let all = slots + extras
        if all.contains(where: { if case .done(changed: true, _) = $0.state { return true }; return false }) { return .changed }
        let done = slots.filter { if case .done = $0.state { return true }; return false }.count
        if done > 0 { return done == slots.count ? .complete : .partial }
        if extras.contains(where: { if case .done = $0.state { return true }; return false }) { return slots.isEmpty ? .complete : .partial }
        return slots.contains(where: { $0.state == .missed }) ? .missed : .none
    }
}

struct DayCompletionMark: View {
    static let calendarSize: CGFloat = 22
    let state: DayCompletionState
    var size: CGFloat = 18
    var body: some View {
        ZStack {
            switch state {
            case .complete: Circle().fill(Color.calendarAccent)
            case .changed: Circle().fill(Color.calendarChange)
            case .partial:
                Circle().strokeBorder(Color.calendarAccent, lineWidth: 1)
                Rectangle().fill(Color.calendarAccent).frame(height: size / 2).offset(y: size / 4)
            case .missed: Circle().strokeBorder(Color.secondary.opacity(0.4), lineWidth: 1)
            case .none: Color.clear
            }
        }.frame(width: size, height: size).clipShape(.circle).accessibilityHidden(true)
    }
}
