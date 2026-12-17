/// Como escrever as notas alteradas depois de transpor.
public enum AccidentalPreference: String, Sendable, CaseIterable, Codable {
    /// Decide pelo tom de destino: tons como F, Bb, Eb e Dm usam bemóis; os demais, sustenidos.
    case auto = "AUTO"
    case sharps = "SHARPS"
    case flats = "FLATS"
}

/// Transposição de acordes. Só a fundamental e o baixo mudam; o sufixo (m7, sus4, 7(9)…) fica.
/// Símbolos que não são acordes ficam como estão.
public enum Transposer {
    /// Tons maiores (pela altura) escritos com bemóis: F, Bb, Eb, Ab, Db. F# fica com sustenido.
    static let flatMajorKeys: Set<Int> = [5, 10, 3, 8, 1]
    /// Tons menores escritos com bemóis: Dm, Gm, Cm, Fm, Bbm, Ebm.
    static let flatMinorKeys: Set<Int> = [2, 7, 0, 5, 10, 3]

    public static func transposeChord(_ chord: Chord, steps: Int, preferFlats: Bool) -> Chord {
        if steps % 12 == 0 { return chord }
        var c = chord
        c.root = Note.fromSemitone(chord.root.semitone + steps, preferFlats: preferFlats)
        c.bass = chord.bass.map { Note.fromSemitone($0.semitone + steps, preferFlats: preferFlats) }
        return c
    }

    /// Transpõe um símbolo escrito. Se não for um acorde, devolve o texto original.
    public static func transposeSymbol(_ symbol: String, steps: Int, preferFlats: Bool) -> String {
        if steps % 12 == 0 { return symbol }
        guard let chord = ChordParser.parse(symbol) else {
            return transposeCompound(symbol, steps: steps, preferFlats: preferFlats)
        }
        return transposeChord(chord, steps: steps, preferFlats: preferFlats).description
    }

    static let compoundRegex = Rx(#"^([(|*]*)(.*?)([)|*,]*)$"#)

    /// Trata símbolos decorados como "(G", "D)", "G*" e "G/B-C".
    static func transposeCompound(_ symbol: String, steps: Int, preferFlats: Bool) -> String {
        guard let g = compoundRegex.matchEntire(symbol) else { return symbol }
        let (prefix, core, suffix) = (g[1], g[2], g[3])
        if core.isEmpty { return symbol }
        // "(A7(9))": o parêntese final pode pertencer ao acorde.
        if suffix.hasPrefix(")"), let chord = ChordParser.parse(core + ")") {
            return prefix + transposeChord(chord, steps: steps, preferFlats: preferFlats).description + String(suffix.dropFirst())
        }
        var parts: [String] = []
        for part in core.splitKeepingEmpty("-") {
            guard let chord = ChordParser.parse(part) else { return symbol }
            parts.append(transposeChord(chord, steps: steps, preferFlats: preferFlats).description)
        }
        return prefix + parts.joined(separator: "-") + suffix
    }

    /// Transpõe um tom como "G", "F#m" ou "Bb". Nulo se o texto não for um tom.
    public static func transposeKey(_ key: String?, steps: Int, preference: AccidentalPreference) -> String? {
        guard let (note, minor) = parseKey(key) else { return nil }
        let semitone = floorMod(note.semitone + steps, 12)
        let flats = shouldUseFlats(semitone, minor: minor, preference: preference)
        return Note.fromSemitone(semitone, preferFlats: flats).description + (minor ? "m" : "")
    }

    /// Sustenidos ou bemóis para o tom de destino.
    public static func preferFlatsFor(originalKey: String?, steps: Int, preference: AccidentalPreference) -> Bool {
        switch preference {
        case .sharps: return false
        case .flats: return true
        case .auto: break
        }
        guard let (note, minor) = parseKey(originalKey) else { return false }
        return shouldUseFlats(floorMod(note.semitone + steps, 12), minor: minor, preference: preference)
    }

    static func shouldUseFlats(_ semitone: Int, minor: Bool, preference: AccidentalPreference) -> Bool {
        switch preference {
        case .sharps: false
        case .flats: true
        case .auto: minor ? flatMinorKeys.contains(semitone) : flatMajorKeys.contains(semitone)
        }
    }

    /// Lê um tom: nota + "m" opcional. Ex.: "Am" -> (A, menor).
    public static func parseKey(_ key: String?) -> (Note, Bool)? {
        let k = key?.trimmed ?? ""
        if k.isEmpty { return nil }
        let minor = k.count > 1 && k.hasSuffix("m")
        guard let note = Note.parse(minor ? String(k.dropLast()) : k) else { return nil }
        return (note, minor)
    }

    /// Transpõe todos os acordes de uma cifra, preservando letra, seções e tablaturas.
    public static func transposeContent(_ content: SongContent, steps: Int, preferFlats: Bool) -> SongContent {
        if steps % 12 == 0 { return content }
        return content.mapChords { transposeSymbol($0, steps: steps, preferFlats: preferFlats) }
    }

    /// Normaliza um deslocamento para -6...+6, o caminho mais curto entre subir e descer.
    public static func normalizeSteps(_ steps: Int) -> Int {
        let m = floorMod(steps, 12)
        return m > 6 ? m - 12 : m
    }
}

/// Graus dos acordes no campo harmônico do tom: em Sol, C vira "IV", Em vira "VIm" e D/F#
/// vira "V/VII". O sufixo do acorde é mantido (G7 em Dó = "V7").
public enum Degrees {
    static let roman = ["I", "II", "III", "IV", "V", "VI", "VII"]
    /// Distância em semitons de cada grau da escala maior.
    static let majorSteps = [0, 2, 4, 5, 7, 9, 11]
    static let letters = Array("CDEFGAB")

    /// Grau de uma nota no tom; fora da escala ganha b ou # ("bVII", "#IV").
    public static func ofNote(_ note: Note, tonic: Note) -> String {
        let interval = floorMod(note.semitone - tonic.semitone, 12)
        if let exact = majorSteps.firstIndex(of: interval) { return roman[exact] }
        // Fora da escala: grau pela letra, para respeitar a grafia (Bb em Dó = bVII).
        let letterDegree = floorMod(letters.firstIndex(of: note.letter)! - letters.firstIndex(of: tonic.letter)!, 7)
        let diff = normalize(interval - majorSteps[letterDegree])
        switch diff {
        case -1: return "b" + roman[letterDegree]
        case 1: return "#" + roman[letterDegree]
        default:
            // Grafia estranha (ex.: dobrado sustenido): o bemol do grau de cima.
            let above = majorSteps.firstIndex { $0 > interval } ?? 0
            return "b" + roman[above]
        }
    }

    /// O acorde em graus, ou nulo quando não é um acorde reconhecido.
    public static func ofChord(_ symbol: String, key: String) -> String? {
        guard let tonic = tonicOf(key), let chord = ChordParser.parse(symbol) else { return nil }
        let bass = chord.bass.map { "/" + ofNote($0, tonic: tonic) } ?? ""
        return ofNote(chord.root, tonic: tonic) + chord.suffix + bass
    }

    /// Tônica do tom ("Am" usa a relativa maior, Dó, para os graus ficarem como no campo maior).
    public static func tonicOf(_ key: String) -> Note? {
        guard let chord = ChordParser.parse(key) else { return nil }
        if chord.isMinor {
            let flats = chord.root.accidental == .flat || "DGCF".contains(chord.root.letter)
            return Note.fromSemitone(chord.root.semitone + 3, preferFlats: flats)
        }
        return chord.root
    }

    /// Troca os acordes de toda a cifra pelos graus; os não reconhecidos ficam como estão.
    public static func apply(to content: SongContent, key: String?) -> SongContent {
        guard let key, tonicOf(key) != nil else { return content }
        return content.mapChords { ofChord($0, key: key) ?? $0 }
    }

    static func normalize(_ d: Int) -> Int {
        let m = floorMod(d, 12)
        return m > 6 ? m - 12 : m
    }
}

/// Tom e acordes mostrados no leitor, com capotraste inteligente: o tom real (o que soa) fica,
/// e os acordes viram as formas a tocar com o capo escolhido.
public struct KeyDisplay: Sendable, Equatable {
    /// Semitons aplicados aos acordes mostrados (-6...+6).
    public let shownSteps: Int
    /// Usar bemóis nos acordes mostrados.
    public let preferFlats: Bool
    /// Tom que soa (original transposto só pelos passos escolhidos).
    public let displayedKey: String?
    /// Tom das formas com o capo ("Capo 2ª (formas de G)"); nulo sem capo.
    public let shapeKey: String?
    /// Tom de referência quando a música não tem tom: o primeiro acorde.
    public let baseKey: String?
    /// Tom em que os acordes estão escritos (o tom real menos o capo da cifra).
    let contentKey: String?

    /// - Parameters:
    ///   - capo: capo em que a cifra foi escrita.
    ///   - steps: transposição escolhida (da música ou do item do repertório).
    ///   - playCapo: capo em que você vai tocar.
    public init(originalKey: String?, content: SongContent, capo: Int, steps rawSteps: Int, playCapo: Int, preference: AccidentalPreference) {
        let steps = Transposer.normalizeSteps(rawSteps)
        let shown = Transposer.normalizeSteps(steps + (capo - playCapo))
        shownSteps = shown
        baseKey = originalKey ?? content.firstChordAsKey
        contentKey = originalKey.flatMap { Transposer.transposeKey($0, steps: -capo, preference: preference) }
            ?? content.firstChordAsKey
        // Bemóis decididos pelo tom das formas que aparecem na tela.
        preferFlats = Transposer.preferFlatsFor(originalKey: contentKey, steps: shown, preference: preference)
        let realKey = Transposer.transposeKey(originalKey, steps: steps, preference: preference) ?? originalKey
        displayedKey = realKey
        shapeKey = playCapo > 0 ? Transposer.transposeKey(realKey, steps: -playCapo, preference: preference) : nil
    }

    /// A cifra como deve aparecer (com graus, se pedido).
    public func shownContent(_ content: SongContent, preference: AccidentalPreference, degrees: Bool) -> SongContent {
        let transposed = Transposer.transposeContent(content, steps: shownSteps, preferFlats: preferFlats)
        guard degrees else { return transposed }
        let key = Transposer.transposeKey(contentKey, steps: shownSteps, preference: preference)
        return Degrees.apply(to: transposed, key: key)
    }
}
