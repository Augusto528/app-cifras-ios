import Foundation

/// Normaliza texto para busca: minúsculas e sem acentos ("Canção" vira "cancao").
public enum TextNormalizer {
    public static func normalize(_ text: String) -> String {
        stripMarks(text.lowercased().trimmed)
    }

    /// Tira os acentos (marcas combinantes) depois de decompor o texto.
    static func stripMarks(_ text: String, allMarks: Bool = false) -> String {
        var out = String.UnicodeScalarView()
        for s in text.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch s.properties.generalCategory {
            case .nonspacingMark: continue
            case .spacingMark, .enclosingMark where allMarks: continue
            default: out.append(s)
            }
        }
        return String(out)
    }
}

/// Monta o texto pesquisável de uma música: título, artista e letra, sem acentos.
public enum SearchIndex {
    public static func build(title: String, artist: String, content: SongContent) -> String {
        let lyrics = content.sections
            .flatMap(\.lines)
            .compactMap { line -> String? in
                switch line {
                case .chords(let l): l.segments.map(\.lyric).joined()
                case .comment(let t): t
                case .tab: nil
                }
            }
            .map { $0.words.joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        // Começa e termina com espaço para facilitar buscas pelo início de palavras.
        return " " + TextNormalizer.normalize("\(title) \(artist) \(lyrics)") + " "
    }
}

/// "3:30" → 210; "210" → 210. Vazio, inválido ou fora de 10 s…1 h → nulo.
public func parseDuration(_ text: String) -> Int? {
    let t = text.trimmed
    if t.isEmpty { return nil }
    let parts = t.splitKeepingEmpty(":")
    var seconds: Int?
    switch parts.count {
    case 1: seconds = Int(parts[0])
    case 2:
        if let m = Int(parts[0].isEmpty ? "0" : parts[0]), let s = Int(parts[1]), s < 60 { seconds = m * 60 + s }
    default: seconds = nil
    }
    guard let seconds, (10...3600).contains(seconds) else { return nil }
    return seconds
}

/// 210 → "3:30".
public func formatDuration(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
}
