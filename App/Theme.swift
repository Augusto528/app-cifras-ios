import CifrasCore
import SwiftUI

/// Cores do app Android (seção 9 do contexto).
enum Palette {
    static let orange = Color(hex: 0xE8590C)

    /// Cor do rótulo de cada tipo de seção (claro / escuro).
    static func section(_ type: SectionType, dark: Bool) -> Color {
        switch type {
        case .chorus: Color(hex: dark ? 0xFF8A80 : 0xC62828)
        case .verse: Color(hex: dark ? 0x82B1FF : 0x1565C0)
        case .preChorus: Color(hex: dark ? 0xEA80FC : 0x6A1B9A)
        case .bridge: Color(hex: dark ? 0xFFB74D : 0xEF6C00)
        case .intro, .outro: Color(hex: dark ? 0x69F0AE : 0x2E7D32)
        case .solo, .interlude: Color(hex: dark ? 0x84FFFF : 0x00838F)
        case .note, .other: Color(hex: dark ? 0xBDBABA : 0x5F5E5E)
        }
    }

    static func tab(dark: Bool) -> Color { Color(hex: dark ? 0xDDDDDD : 0x3B3B3B) }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
