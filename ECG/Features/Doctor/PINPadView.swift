import SwiftUI

/// Clinic PIN entry. Too many wrong tries lock it for a while.
struct PINPadView: View {
    @Environment(DemoStore.self) private var store
    let onSuccess: () -> Void

    @State private var entered = ""
    @State private var shakes = 0
    @State private var message: String?

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9"]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let lockedUntil = store.pinLockedUntil.flatMap { context.date < $0 ? $0 : nil }
            VStack(spacing: 24) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.tint)
                Text("This area is for the care team. Enter the clinic PIN.")
                    .multilineTextAlignment(.center)
                HStack(spacing: 18) {
                    ForEach(0..<4, id: \.self) { index in
                        Circle()
                            .fill(index < entered.count ? Color.primary : .clear)
                            .overlay(Circle().stroke(.primary, lineWidth: 1.5))
                            .frame(width: 14, height: 14)
                    }
                }
                .modifier(Shake(animatableData: CGFloat(shakes)))
                .accessibilityElement()
                .accessibilityLabel(Text("\(entered.count) of 4 digits entered"))
                status(lockedUntil: lockedUntil, now: context.date)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                    .frame(minHeight: 20)
                keypad
                    .disabled(lockedUntil != nil)
                    .opacity(lockedUntil != nil ? 0.4 : 1)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func status(lockedUntil: Date?, now: Date) -> some View {
        if let lockedUntil {
            let seconds = max(Int(lockedUntil.timeIntervalSince(now).rounded(.up)), 0)
            Text("Too many tries. Try again in \(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))).")
        } else if let message {
            Text(message)
        } else {
            Text(verbatim: " ")
        }
    }

    private var keypad: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 20), count: 3), spacing: 16) {
            ForEach(keys, id: \.self) { key in
                keyButton(key)
            }
            Color.clear.frame(width: 76, height: 76)
            keyButton("0")
            Button {
                if !entered.isEmpty { entered.removeLast() }
            } label: {
                Image(systemName: "delete.left")
                    .font(.title2)
                    .frame(width: 76, height: 76)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete")
        }
    }

    private func keyButton(_ digit: String) -> some View {
        Button {
            type(digit)
        } label: {
            Text(verbatim: digit)
                .font(.title.weight(.medium))
                .frame(width: 56, height: 56)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }

    private func type(_ digit: String) {
        guard entered.count < 4 else { return }
        message = nil
        entered += digit
        guard entered.count == 4 else { return }
        let attempt = entered
        entered = ""
        switch store.verifyPIN(attempt) {
        case .correct:
            onSuccess()
        case .wrong(let attemptsLeft):
            withAnimation(.default) { shakes += 1 }
            message = String(localized: "Wrong PIN. \(attemptsLeft) tries left.")
        case .locked:
            withAnimation(.default) { shakes += 1 }
        }
    }
}

nonisolated struct Shake: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(animatableData * .pi * 4), y: 0))
    }
}
