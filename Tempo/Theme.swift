import SwiftUI

/// Палитра и общие элементы оформления Tempo.
enum Theme {
    static let blue = Color(red: 0.30, green: 0.42, blue: 1.00)
    static let violet = Color(red: 0.56, green: 0.36, blue: 0.97)
    static let pink = Color(red: 0.95, green: 0.30, blue: 0.62)
    static let mint = Color(red: 0.20, green: 0.84, blue: 0.70)

    static var brand: LinearGradient {
        LinearGradient(colors: [blue, violet, pink], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Фон окна: мягкие цветные пятна.
struct AuroraBackground: View {
    @Environment(\.colorScheme) private var scheme
    private let drift = true   // фон статичный: анимация сильно грузила процессор

    var body: some View {
        GeometryReader { g in
            let d = max(g.size.width, g.size.height)
            let k: Double = scheme == .dark ? 0.34 : 0.22
            ZStack(alignment: .topLeading) {
                Color(nsColor: .windowBackgroundColor)
                blob(Theme.blue, d * 0.95, k)
                    .offset(x: drift ? -d * 0.10 : -d * 0.28, y: drift ? -d * 0.34 : -d * 0.24)
                blob(Theme.violet, d * 0.85, k * 0.9)
                    .offset(x: drift ? g.size.width * 0.50 : g.size.width * 0.30, y: drift ? d * 0.02 : d * 0.14)
                blob(Theme.pink, d * 0.75, k * 0.7)
                    .offset(x: drift ? g.size.width * 0.10 : g.size.width * 0.30, y: drift ? g.size.height * 0.62 : g.size.height * 0.48)
                blob(Theme.mint, d * 0.60, k * 0.55)
                    .offset(x: drift ? g.size.width * 0.70 : g.size.width * 0.55, y: drift ? g.size.height * 0.55 : g.size.height * 0.70)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func blob(_ c: Color, _ size: CGFloat, _ opacity: Double) -> some View {
        Circle()
            .fill(RadialGradient(colors: [c.opacity(opacity), c.opacity(0)], center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
    }
}

/// Стеклянная панель: полупрозрачный материал и тонкая светлая кромка.
struct GlassPanel: ViewModifier {
    var radius: CGFloat = 22
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content
            .background(scheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(
                        colors: [Color.white.opacity(scheme == .dark ? 0.22 : 0.85), Color.white.opacity(scheme == .dark ? 0.04 : 0.15)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            )
            .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.08), radius: 10, y: 4)
    }
}

extension View {
    func glass(radius: CGFloat = 22) -> some View { modifier(GlassPanel(radius: radius)) }
}

/// Лёгкий подъём при наведении.
struct HoverLift: ViewModifier {
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(on ? 1.015 : 1)
            .offset(y: on ? -2 : 0)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: on)
            .onHover { on = $0 }
    }
}

extension View {
    func hoverLift() -> some View { modifier(HoverLift()) }
}

/// Кнопка в виде капсулы с градиентом.
struct PillButtonStyle: ButtonStyle {
    var tint: AnyShapeStyle = AnyShapeStyle(Theme.brand)
    var foreground: Color = .white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(foreground)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(tint, in: Capsule())
            .shadow(color: Theme.violet.opacity(0.35), radius: configuration.isPressed ? 2 : 8, y: configuration.isPressed ? 1 : 4)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
