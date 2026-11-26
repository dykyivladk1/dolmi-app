import SwiftUI

/// The look of the app, taken from the orb: a night sky, its blue and violet light, and gold while the user speaks.
enum Theme {
    static let night = Color(red: 0.020, green: 0.024, blue: 0.070)
    static let blue = Color(red: 0.12, green: 0.45, blue: 1.00)
    static let violet = Color(red: 0.62, green: 0.27, blue: 0.96)
    static let cyan = Color(red: 0.40, green: 0.88, blue: 1.00)
    static let gold = Color(red: 1.00, green: 0.74, blue: 0.26)
    static let ember = Color(red: 0.96, green: 0.38, blue: 0.10)
    static let warning = Color(red: 1.00, green: 0.62, blue: 0.36)

    static func accent(gold isGold: Bool) -> Color { isGold ? gold : cyan }

    static func flow(gold isGold: Bool) -> LinearGradient {
        LinearGradient(colors: isGold ? [gold, ember] : [blue, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The background: soft light that seems to come from the orb.
struct Aurora: View {
    var gold = false
    /// Loudness 0...1; the light near the orb swells with it.
    var level: Double = 0

    var body: some View {
        ZStack {
            Theme.night
            glow(Theme.violet, 0.22, at: UnitPoint(x: 0.0, y: 0.08), size: 0.62)
            glow(Theme.cyan, 0.10, at: UnitPoint(x: 1.05, y: 0.30), size: 0.55)
            glow(Theme.blue, 0.30 + 0.18 * level, at: UnitPoint(x: 0.5, y: 0.86), size: 0.60)
                .opacity(gold ? 0 : 1)
            glow(Theme.ember, 0.30 + 0.18 * level, at: UnitPoint(x: 0.5, y: 0.86), size: 0.60)
                .opacity(gold ? 1 : 0)
        }
        .animation(.easeInOut(duration: 0.8), value: gold)
        .animation(.easeOut(duration: 0.25), value: level)
        .ignoresSafeArea()
    }

    private func glow(_ color: Color, _ strength: Double, at centre: UnitPoint, size: CGFloat) -> some View {
        EllipticalGradient(colors: [color.opacity(strength), color.opacity(0)], center: centre,
                           startRadiusFraction: 0, endRadiusFraction: size)
    }
}

extension View {
    /// A pane of dark glass with a light edge. `edge` replaces the white edge with a coloured one.
    func glass<S: InsettableShape>(_ shape: S, edge: LinearGradient? = nil) -> some View {
        background(shape.fill(Color.white.opacity(0.065)))
            .overlay(shape.strokeBorder(
                edge ?? LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: edge == nil ? 1 : 1.5))
    }

    func glassCard(edge: LinearGradient? = nil) -> some View {
        glass(RoundedRectangle(cornerRadius: 22, style: .continuous), edge: edge)
    }
}
