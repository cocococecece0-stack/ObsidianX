import SwiftUI

enum OX {
    static let ink = Color(red: 0.052, green: 0.05, blue: 0.075)
    static let iris = Color(red: 0.77, green: 0.67, blue: 1)
    static let mint = Color(red: 0.46, green: 0.91, blue: 0.77)
    static let display = Font.system(.largeTitle, design: .rounded, weight: .bold)
    static let token = Font.system(.caption, design: .monospaced, weight: .semibold)
}

struct Panel<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    let content: () -> Content
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }
    var body: some View {
        content().padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if opaque { Color(white: 0.13) }
                else { Rectangle().fill(.ultraThinMaterial) }
            }
            .clipShape(.rect(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.10)) }
    }
}

struct ObsidianButton: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(OX.ink).background(OX.iris, in: .rect(cornerRadius: 16))
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(reduced ? nil : .spring(duration: 0.28), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

struct Crystal: View {
    var body: some View {
        Canvas { context, size in
            func facet(_ points: [(Double, Double)], _ tint: Color) {
                var line = Path()
                line.addLines(points.map { CGPoint(x: size.width * $0.0, y: size.height * $0.1) })
                line.closeSubpath()
                context.fill(line, with: .color(tint))
                context.stroke(line, with: .color(.white.opacity(0.14)), lineWidth: 0.7)
            }
            let tip = (0.63,0.02), l = (0.22,0.30), r = (0.89,0.33), c = (0.56,0.45)
            let foot = (0.42,0.98), a = (0.12,0.74), b = (0.76,0.84)
            facet([tip,l,c], OX.iris)
            facet([tip,c,r], Color.indigo)
            facet([l,a,c], Color.purple.opacity(0.65))
            facet([a,foot,c], Color.indigo.opacity(0.55))
            facet([c,foot,b], Color(red: 0.27, green: 0.16, blue: 0.55))
            facet([c,b,r], Color(red: 0.54, green: 0.33, blue: 0.98))
        }.aspectRatio(0.82, contentMode: .fit).shadow(color: .purple.opacity(0.45), radius: 22)
            .accessibilityHidden(true)
    }
}

extension View {
    func obsidianList() -> some View {
        scrollContentBackground(.hidden).background(OX.ink.ignoresSafeArea())
    }
}

extension Loader {
    var title: String { self == .neoForge ? "NeoForge" : rawValue.capitalized }
}
