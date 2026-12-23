import SwiftUI

extension EnvironmentValues {
    /// Cor da área (Cifras, Partituras, Repertórios, Sistema), escolhida em Configurações.
    @Entry var areaColor = Palette.orange
}

/// Cores que seguem a cor da área e o tema claro/escuro (9.1): selo do tom, cartões, destaques.
struct AreaStyle: ShapeStyle {
    enum Role { case accent, container, onContainer, secondaryContainer, card }
    let role: Role

    func resolve(in env: EnvironmentValues) -> Color { Self.color(role, env.areaColor, dark: env.colorScheme == .dark) }

    static func color(_ role: Role, _ accent: Color, dark: Bool) -> Color {
        let mix = { (a: Color, b: Color, f: Double) in a.mix(with: b, by: f, in: .device) }
        switch role {
        case .accent: return dark ? mix(accent, .white, 0.35) : accent
        case .container: return dark ? mix(accent, .black, 0.35) : mix(accent, .white, 0.8)
        case .onContainer: return dark ? mix(accent, .white, 0.8) : mix(accent, .black, 0.7)
        case .secondaryContainer: return dark ? mix(accent, Color(hex: 0x2A2828), 0.75) : mix(accent, .white, 0.88)
        case .card: return mix(Color(hex: dark ? 0x2A2727 : 0xEDE8E8), accent, 0.04)
        }
    }
}

extension ShapeStyle where Self == AreaStyle {
    static var area: AreaStyle { AreaStyle(role: .accent) }
    static var areaContainer: AreaStyle { AreaStyle(role: .container) }
    static var onAreaContainer: AreaStyle { AreaStyle(role: .onContainer) }
    static var areaSecondary: AreaStyle { AreaStyle(role: .secondaryContainer) }
    static var card: AreaStyle { AreaStyle(role: .card) }
}

/// Degradê do próximo repertório e do cabeçalho do repertório.
struct AreaGradient: ShapeStyle {
    func resolve(in env: EnvironmentValues) -> LinearGradient {
        let dark = env.colorScheme == .dark
        return LinearGradient(colors: [AreaStyle.color(.container, env.areaColor, dark: dark), AreaStyle.color(.secondaryContainer, env.areaColor, dark: dark)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct AreaModifier: ViewModifier {
    let color: Color
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.environment(\.areaColor, color).tint(AreaStyle.color(.accent, color, dark: scheme == .dark))
    }
}

extension View {
    /// Pinta a tela com a cor de uma área.
    func area(_ color: Color) -> some View { modifier(AreaModifier(color: color)) }

    /// Cartão padrão do app: canto de 16 pt, sem contorno; destacado quando aberto na prévia ou marcado.
    func cardBackground(highlighted: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        return background(highlighted ? AnyShapeStyle(.areaSecondary) : AnyShapeStyle(.card), in: shape)
            .overlay { if highlighted { shape.strokeBorder(.area, lineWidth: 2) } }
            .contentShape(shape)
    }
}

/// Selo do tom; apagado para "–" (sem tom) e "PDF".
struct KeyBadge: View {
    let text: String
    var muted = false

    var body: some View {
        Text(text).font(.headline.bold()).lineLimit(1)
            .padding(.horizontal, 8).frame(minWidth: 52, minHeight: 36)
            .foregroundStyle(muted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.onAreaContainer))
            .background(muted ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.areaContainer), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Pílula de escolha (abas, filtros): cor cheia quando ativa.
struct Pill: View {
    let title: String
    var icon: String?
    var color: Color?
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                if let color { Circle().fill(color).frame(width: 10, height: 10) }
                Text(title).lineLimit(1)
            }
            .font(.subheadline.weight(on ? .semibold : .regular))
            .padding(.horizontal, 14).frame(minHeight: 40)
            .foregroundStyle(on ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
            .background(on ? AnyShapeStyle(.area) : AnyShapeStyle(.card), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Botão "+" redondo no canto inferior direito.
struct PlusMenu<Items: View>: View {
    @ViewBuilder let items: Items

    var body: some View {
        Menu { items } label: { PlusLabel() }.padding(24).accessibilityLabel("Adicionar")
    }
}

struct PlusLabel: View {
    var body: some View {
        Image(systemName: "plus").font(.title2.bold()).foregroundStyle(.background)
            .frame(width: 60, height: 60).background(.area, in: Circle()).shadow(radius: 4, y: 2)
    }
}
