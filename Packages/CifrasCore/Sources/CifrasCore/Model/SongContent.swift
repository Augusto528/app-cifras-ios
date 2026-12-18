/// Conteúdo estruturado de uma cifra, o formato salvo no banco e no backup (JSON).
///
/// A cifra é dividida em seções (intro, verso, refrão…). Cada seção tem linhas, e cada linha de
/// letra é quebrada em segmentos: um acorde e o trecho da letra que começa nele. Assim a
/// transposição altera só os acordes e nunca toca na letra.
public struct SongContent: Sendable, Equatable, Codable {
    public static let currentVersion = 1
    public static let empty = SongContent()

    public var version: Int
    public var sections: [Section]

    public init(version: Int = SongContent.currentVersion, sections: [Section] = []) {
        self.version = version
        self.sections = sections
    }

    public var isEmpty: Bool { sections.allSatisfy { $0.lines.allSatisfy(\.isBlank) } }

    /// Troca cada acorde pelo resultado de `transform` (transpor, graus…).
    public func mapChords(_ transform: (String) -> String) -> SongContent {
        var copy = self
        copy.sections = sections.map { section in
            var s = section
            s.lines = section.lines.map { line in
                guard case .chords(let l) = line else { return line }
                return .chords(ChordLyricLine(segments: l.segments.map { seg in
                    Segment(chord: seg.chord.map(transform), lyric: seg.lyric)
                }))
            }
            return s
        }
        return copy
    }

    /// Primeiro acorde reconhecido, como tom ("Am", "G"), para músicas sem tom.
    public var firstChordAsKey: String? {
        for section in sections {
            for case .chords(let line) in section.lines {
                for seg in line.segments {
                    if let c = ChordParser.parse(seg.chord) {
                        return c.root.description + (c.isMinor ? "m" : "")
                    }
                }
            }
        }
        return nil
    }

    enum CodingKeys: String, CodingKey { case version, sections }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? SongContent.currentVersion
        sections = try c.decodeIfPresent([Section].self, forKey: .sections) ?? []
    }
}

public enum SectionType: String, Sendable, Codable, CaseIterable {
    case intro = "INTRO", verse = "VERSE", preChorus = "PRE_CHORUS", chorus = "CHORUS", bridge = "BRIDGE"
    case solo = "SOLO", interlude = "INTERLUDE", outro = "OUTRO", note = "NOTE", other = "OTHER"

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SectionType(rawValue: raw) ?? .other
    }
}

public struct Section: Sendable, Equatable, Codable {
    public var type: SectionType
    /// Rótulo como aparece na cifra ("Refrão", "Primeira parte").
    public var label: String?
    public var lines: [Line]
    /// Número da seção na cifra, só para a tela (recolher partes); não é salvo.
    public var key: Int

    public init(type: SectionType = .other, label: String? = nil, lines: [Line] = [], key: Int = -1) {
        self.type = type
        self.label = label
        self.lines = lines
        self.key = key
    }

    enum CodingKeys: String, CodingKey { case type, label, lines }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(SectionType.self, forKey: .type) ?? .other
        label = try c.decodeIfPresent(String.self, forKey: .label)
        lines = try c.decodeIfPresent([Line].self, forKey: .lines) ?? []
        key = -1
    }

    // Igual ao Android: valores padrão não são gravados.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if type != .other { try c.encode(type, forKey: .type) }
        try c.encodeIfPresent(label, forKey: .label)
        if !lines.isEmpty { try c.encode(lines, forKey: .lines) }
    }
}

/// Uma linha da cifra. No JSON, o campo `kind` diz o tipo: "chords", "tab" ou "comment".
public enum Line: Sendable, Equatable, Codable {
    /// Letra com acordes. Linha vazia = sem segmentos.
    case chords(ChordLyricLine)
    /// Tablatura, preservada exatamente como foi escrita.
    case tab(String)
    /// Observação livre.
    case comment(String)

    public static let blank = Line.chords(ChordLyricLine())

    public var isBlank: Bool {
        switch self {
        case .chords(let l): l.isBlank
        case .tab(let t), .comment(let t): t.isBlank
        }
    }

    public var isTab: Bool { if case .tab = self { true } else { false } }

    enum CodingKeys: String, CodingKey { case kind, segments, text }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "tab": self = .tab(try c.decodeIfPresent(String.self, forKey: .text) ?? "")
        case "comment": self = .comment(try c.decodeIfPresent(String.self, forKey: .text) ?? "")
        default: self = .chords(ChordLyricLine(segments: try c.decodeIfPresent([Segment].self, forKey: .segments) ?? []))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .chords(let l):
            try c.encode("chords", forKey: .kind)
            if !l.segments.isEmpty { try c.encode(l.segments, forKey: .segments) }
        case .tab(let t):
            try c.encode("tab", forKey: .kind)
            try c.encode(t, forKey: .text)
        case .comment(let t):
            try c.encode("comment", forKey: .kind)
            try c.encode(t, forKey: .text)
        }
    }
}

/// Linha de letra com acordes. Cada segmento começa num acorde (ou nenhum, no início da linha).
public struct ChordLyricLine: Sendable, Equatable {
    public var segments: [Segment]

    public init(segments: [Segment] = []) { self.segments = segments }

    public var isBlank: Bool { segments.allSatisfy { $0.chord == nil && $0.lyric.isBlank } }
    public var hasChords: Bool { segments.contains { $0.chord != nil } }
    public var hasLyrics: Bool { segments.contains { $0.lyric.isNotBlank } }
}

/// Um acorde (como escrito, ex. "F#m7" ou "C/E"; também "|" ou "(2x)", que não são transpostos)
/// e o trecho da letra que começa nele.
public struct Segment: Sendable, Equatable, Codable {
    public var chord: String?
    public var lyric: String

    public init(chord: String? = nil, lyric: String = "") {
        self.chord = chord
        self.lyric = lyric
    }

    enum CodingKeys: String, CodingKey { case chord, lyric }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chord = try c.decodeIfPresent(String.self, forKey: .chord)
        lyric = try c.decodeIfPresent(String.self, forKey: .lyric) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(chord, forKey: .chord)
        if !lyric.isEmpty { try c.encode(lyric, forKey: .lyric) }
    }
}

/// Acordes distintos de uma música, na ordem em que aparecem.
public enum SongChords {
    public static func of(_ content: SongContent) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for section in content.sections {
            for case .chords(let line) in section.lines {
                for seg in line.segments {
                    guard let chord = seg.chord?.trimmed, ChordParser.isChord(chord), seen.insert(chord).inserted else { continue }
                    out.append(chord)
                }
            }
        }
        return out
    }
}
