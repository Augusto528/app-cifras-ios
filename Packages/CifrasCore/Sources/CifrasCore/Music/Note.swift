/// Acidente de uma nota escrita.
public enum Accidental: Sendable, Equatable {
    case natural, sharp, flat

    public var symbol: String {
        switch self {
        case .natural: ""
        case .sharp: "#"
        case .flat: "b"
        }
    }

    public var offset: Int {
        switch self {
        case .natural: 0
        case .sharp: 1
        case .flat: -1
        }
    }

    public static func from(symbol c: Character) -> Accidental? {
        switch c {
        case "#", "♯": .sharp
        case "b", "♭": .flat
        default: nil
        }
    }
}

/// Uma nota musical como escrita: letra (A a G) e acidente.
public struct Note: Sendable, Equatable, CustomStringConvertible {
    public let letter: Character
    public let accidental: Accidental

    public init?(letter: Character, accidental: Accidental = .natural) {
        guard Note.naturalSemitones[letter] != nil else { return nil }
        self.letter = letter
        self.accidental = accidental
    }

    /// Altura em semitons a partir de C (0 a 11).
    public var semitone: Int { floorMod(Note.naturalSemitones[letter]! + accidental.offset, 12) }

    public var description: String { "\(letter)\(accidental.symbol)" }

    static let naturalSemitones: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
    static let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    static let flatNames = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

    /// Nota com a grafia preferida para uma altura (0 a 11).
    public static func fromSemitone(_ semitone: Int, preferFlats: Bool) -> Note {
        parse((preferFlats ? flatNames : sharpNames)[floorMod(semitone, 12)])!
    }

    /// Lê uma nota como "C", "F#", "Bb", "E♭". Nulo se não for uma nota.
    public static func parse(_ text: String) -> Note? {
        let chars = Array(text)
        guard !chars.isEmpty, chars.count <= 2 else { return nil }
        var acc = Accidental.natural
        if chars.count == 2 {
            guard let a = Accidental.from(symbol: chars[1]) else { return nil }
            acc = a
        }
        return Note(letter: chars[0], accidental: acc)
    }
}

/// Acorde: fundamental, sufixo (m7, sus4, 7(9)…) e baixo opcional (C/E).
public struct Chord: Sendable, Equatable, CustomStringConvertible {
    public var root: Note
    public var suffix: String
    public var bass: Note?

    public init(root: Note, suffix: String = "", bass: Note? = nil) {
        self.root = root
        self.suffix = suffix
        self.bass = bass
    }

    public var description: String { root.description + suffix + (bass.map { "/" + $0.description } ?? "") }

    /// Acorde menor (Am, Cm7, Fmin…), mas não "maj".
    public var isMinor: Bool {
        (suffix.hasPrefix("m") && !suffix.hasPrefix("maj")) || suffix.hasPrefix("min")
    }
}

/// Reconhece símbolos de acorde em notação popular (a usada em cifras brasileiras).
///
/// Aceita: maiores e menores, sétimas, extensões (9, 11, 13, add9, 7(9), 7(b13)), suspensos,
/// diminutos (dim, º, °), meio-diminutos (m7(b5), ø), aumentados (aug, +, 5+), inversões e
/// baixos (C/E, D/F#), sustenidos e bemóis (inclusive ♯ e ♭).
public enum ChordParser {
    static let chordRegex = Rx(#"^([A-G])([#b♯♭]?)(.*?)(?:/([A-G])([#b♯♭]?))?$"#)

    /// Tokens permitidos no sufixo; o sufixo só vale se for escrito inteiro com eles.
    static let suffixRegex = Rx(#"^(?:maj|min|dim|aug|sus|add|alt|omit|no|M|m|º|°|ø|Δ|\+|-|[0-9]|[()#b♯♭/,.])*$"#)

    public static func parse(_ symbol: String?) -> Chord? {
        guard let symbol, symbol.isNotBlank else { return nil }
        let text = symbol.trimmed
        guard let g = chordRegex.matchEntire(text) else { return nil }
        let suffix = g[3]
        guard suffixRegex.matches(suffix), isPlausibleSuffix(suffix) else { return nil }
        guard let root = Note.parse(g[1] + g[2]) else { return nil }
        var bass: Note?
        if !g[4].isEmpty {
            guard let b = Note.parse(g[4] + g[5]) else { return nil }
            bass = b
        }
        return Chord(root: root, suffix: suffix, bass: bass)
    }

    public static func isChord(_ symbol: String) -> Bool { parse(symbol) != nil }

    /// Evita aceitar palavras que só por acaso cabem na gramática, como "A(".
    static func isPlausibleSuffix(_ suffix: String) -> Bool {
        var depth = 0
        for c in suffix {
            if c == "(" { depth += 1 }
            if c == ")" { depth -= 1; if depth < 0 { return false } }
        }
        if depth != 0 { return false }
        if suffix.hasSuffix("/") || suffix.hasSuffix(",") || suffix.hasSuffix(".") { return false }
        if suffix.hasPrefix("/") || suffix.hasPrefix(",") { return false }
        return true
    }
}
