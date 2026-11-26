import SwiftUI

/// The look of the app: flat solid colours on near black. The only blended colours are the orb's own surface.
enum Theme {
    static let background = Color(red: 0.043, green: 0.043, blue: 0.059)
    static let surface = Color(red: 0.095, green: 0.095, blue: 0.122)
    static let blue = Color(red: 0.12, green: 0.45, blue: 1.00)
    static let cyan = Color(red: 0.40, green: 0.80, blue: 1.00)
    static let gold = Color(red: 1.00, green: 0.74, blue: 0.26)
    static let warning = Color(red: 1.00, green: 0.62, blue: 0.36)

    /// Blue like the orb, gold while the user speaks.
    static func accent(gold isGold: Bool) -> Color { isGold ? gold : cyan }
}

extension View {
    /// A solid panel, outlined in `edge` if one is given.
    func panel<S: InsettableShape>(_ shape: S, edge: Color? = nil) -> some View {
        background(shape.fill(Theme.surface))
            .overlay(shape.strokeBorder(edge ?? .clear, lineWidth: 1.5))
    }

    func card(edge: Color? = nil) -> some View {
        panel(RoundedRectangle(cornerRadius: 20, style: .continuous), edge: edge)
    }
}
