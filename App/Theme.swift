import CifrasCore
import SwiftUI

/// Cores do app Android (seção 9 do contexto).
enum Palette {
    static let orange = Color(hex: 0xE8590C)
    /// Estrela de favorita.
    static let favorite = Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? 0xFFC24B : 0xB7791F)) })
    /// Padrões do calendário: tocadas e ensaios.
    static let event = Color(hex: 0x1E6FD9)
    static let rehearsal = Color(hex: 0x2E8B57)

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

extension Color {
    /// Cor guardada como ARGB (formato do backup do Android).
    init(argb: Int64) {
        let v = UInt32(truncatingIfNeeded: argb)
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255, opacity: Double((v >> 24) & 0xFF) / 255)
    }

    var argb: Int64 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        let c = { (x: CGFloat) in Int64((x * 255).rounded()) }
        return (c(a) << 24) | (c(r) << 16) | (c(g) << 8) | c(b)
    }
}

extension Color {
    /// Cor guardada nas preferências como o número ARGB em texto; vazio = padrão.
    init?(pref: String) {
        guard let v = Int64(pref) else { return nil }
        self.init(argb: v)
    }
}

/// Chaves das preferências (as mesmas telas e padrões do Android, seção 6.4).
enum Prefs {
    static let theme = "theme"
    static let fontSize = "fontSize"
    static let columns = "columns"
    static let accidental = "accidental"
    static let degrees = "degrees"
    static let lyricsOnly = "lyricsOnly"
    static let scrollLevel = "scrollLevel"
    static let pedalKeys = "pedalKeys"
    static let pedalHold = "pedalHold"
    static let pedalTurn = "pedalTurn"
    static let pedalDebounce = "pedalDebounce"
    static let pedalHalfTurn = "pedalHalfTurn"
    static let instrument = "instrument"
    static let chordStrip = "chordStrip"
    static let metronomeSound = "metronomeSound"
    static let fontStyle = "fontStyle"
    static let chordColor = "chordColor"
    static let chordStyle = "chordStyle"
    static let colorSongs = "colorSongs"
    static let colorScores = "colorScores"
    static let colorSetlists = "colorSetlists"
    static let colorSystem = "colorSystem"
    static let colorEvents = "colorEvents"
    static let colorRehearsals = "colorRehearsals"
    static let libraryPreview = "libraryPreview"
}
