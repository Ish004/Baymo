import SwiftUI

/// A round Liquid Glass button with an icon, for the header and the toolbar.
struct GlassCircleButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }
}

extension View {
    /// A small caps label on top of a card or block, like "NEXT CHECK".
    func cardLabel<S: ShapeStyle>(_ style: S = HierarchicalShapeStyle.secondary) -> some View {
        font(.footnote.weight(.semibold))
            .textCase(.uppercase)
            .kerning(0.6)
            .foregroundStyle(style)
    }
}

/// Status colours. Each one is paired with a shape (`StatusMark`), so colour is never the only signal.
extension Color {
    /// Shared action accents, used by shortcuts, entry forms and history cards.
    static let symptomAccent = Color(light: 0x008A94, dark: 0x55D9DC)
    static let journalAccent = Color(light: 0x008A94, dark: 0x55D9DC)

    /// Working: a dot.
    static let statusWorking = Color(light: 0x2E7D4F, dark: 0x30D158)
    /// Needs fixing or paused: a diamond or a pause glyph.
    static let statusFix = Color(light: 0xC98A2B, dark: 0xE0A44A)
    /// Text on an amber block.
    static let statusFixText = Color(light: 0x8A5A00, dark: 0xF2C46D)
    /// The background of a block that needs fixing.
    static let statusFixBackground = Color(light: 0xFFF3DC, dark: 0x3A2E17)
    static let statusFixBorder = Color(light: 0xF0D58A, dark: 0x6E5622)

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// The shape that goes with a status colour.
struct StatusMark: View {
    enum Shape {
        /// Working or done.
        case dot
        /// Needs fixing, or done with a change.
        case diamond
        /// Waiting, missed or still to come.
        case ring
    }

    let shape: Shape
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Group {
            switch shape {
            case .dot:
                Circle().fill(color)
            case .diamond:
                Rectangle()
                    .fill(color)
                    .frame(width: size * 0.78, height: size * 0.78)
                    .rotationEffect(.degrees(45))
            case .ring:
                Circle().strokeBorder(color, lineWidth: max(1.5, size / 5))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
