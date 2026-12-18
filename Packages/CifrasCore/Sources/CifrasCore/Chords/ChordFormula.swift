/// As notas de um acorde, em semitons a partir da fundamental.
///
/// `intervals` traz cada nota uma vez, em ordem crescente, podendo passar da oitava (9ª = 14,
/// 11ª = 17, 13ª = 21). `optional` marca as notas que podem ficar de fora num desenho de
/// violão sem descaracterizar o acorde (em geral a 5ª justa).
public struct ChordFormula: Sendable, Equatable {
    public let root: Int
    public let intervals: [Int]
    public let bass: Int?
    public let optional: Set<Int>

    /// Classes de altura (0 a 11) de todas as notas, inclusive o baixo.
    public var pitchClasses: Set<Int> {
        Set(intervals.map { floorMod(root + $0, 12) }).union(bass.map { [$0] } ?? [])
    }

    /// Nota mais grave: o baixo depois da barra, ou a fundamental.
    public var lowest: Int { bass ?? root }

    /// Classes de altura que um desenho precisa conter.
    public var required: Set<Int> {
        Set(intervals.filter { !optional.contains($0) }.map { floorMod(root + $0, 12) }).union(bass.map { [$0] } ?? [])
    }
}

/// Traduz um símbolo de acorde (notação popular brasileira e internacional) em notas.
///
/// Exemplos: C, Cm, C7, C7M, Cmaj7, Cm7(b5), Cº, C°7, Cø, C+, C5+, C6, C6(9), C6/9, C7(9),
/// C7(9-), C7(b9), C7(#9), C9, Cm9, C(9), Cadd9, C2, C4, Csus4, C7(4), C7/4, C7(11), C7(#11),
/// C7(13), C7(b13), C13, C5, C/E, D7M/F#.
public enum ChordFormulas {
    private enum Mode { case normal, sus, add, omit }

    public static func of(_ symbol: String) -> ChordFormula? { ChordParser.parse(symbol).map(of) }

    public static func of(_ chord: Chord) -> ChordFormula {
        let s = Array(chord.suffix.replacingOccurrences(of: "♯", with: "#").replacingOccurrences(of: "♭", with: "b")
            .replacingOccurrences(of: "Δ", with: "maj7"))
        func starts(_ p: String, _ at: Int) -> Bool {
            let pc = Array(p)
            return at + pc.count <= s.count && Array(s[at..<at + pc.count]) == pc
        }
        func isDigit(_ i: Int) -> Bool { i < s.count && s[i].isAsciiDigit }

        var third: Int? = 4
        var fifth: Int? = 7
        var seventh: Int?
        var sixth = false
        var dim = false
        var impliedMajorSeventh = false
        var powerChord = false
        var extensions = Set<Int>()
        // 9, 11 ou 13 soltos (fora de parênteses e sem "add") implicam a 7ª.
        var needsSeventh = false

        var i = 0
        // Qualidade, no começo do sufixo.
        if starts("maj", 0) { impliedMajorSeventh = true; i = 3 }
        else if starts("min", 0) { third = 3; i = 3 }
        else if starts("dim", 0) { third = 3; fifth = 6; dim = true; i = 3 }
        else if starts("aug", 0) { fifth = 8; i = 3 }
        else if starts("m", 0) { third = 3; i = 1 }
        else if starts("M", 0) && !starts("M7", 0) { i = 1 } // "CM" = maior
        else if starts("º", 0) || starts("°", 0) { third = 3; fifth = 6; dim = true; i = 1 }
        else if starts("ø", 0) { third = 3; fifth = 6; seventh = 10; i = 1 }
        else if starts("+", 0) { fifth = 8; i = 1 }
        else if starts("-", 0) && s.count > 1 && !s[1].isAsciiDigit { third = 3; i = 1 }
        else if s == ["-"] { third = 3; i = 1 }
        if impliedMajorSeventh && (i >= s.count || !s[i].isAsciiDigit) { seventh = 11 }

        var depth = 0
        var mode = Mode.normal
        while i < s.count {
            let c = s[i]
            if c == "(" { depth += 1; i += 1 }
            else if c == ")" { depth -= 1; i += 1 }
            else if c == "/" || c == "," || c == "." { i += 1 }
            else if starts("sus", i) {
                mode = .sus; i += 3
                if !isDigit(i) { third = nil; extensions.insert(5) }
            }
            else if starts("add", i) { mode = .add; i += 3 }
            else if starts("omit", i) { mode = .omit; i += 4 }
            else if starts("no", i) { mode = .omit; i += 2 }
            else if starts("alt", i) { seventh = seventh ?? 10; extensions.insert(13); extensions.insert(20); fifth = nil; i += 3 }
            else if starts("maj", i) { impliedMajorSeventh = true; i += 3 }
            else if starts("dim", i) || c == "º" || c == "°" { third = 3; fifth = 6; dim = true; i += c == "d" ? 3 : 1 }
            else if starts("aug", i) { fifth = 8; i += 3 }
            else if c == "M" { seventh = 11; i += 1 } // 7M, M7
            else if c == "m" { third = 3; i += 1 }
            else if c == "#" || c == "b" || c == "+" || c == "-" || c.isAsciiDigit {
                // Número com acidente antes (b9, #11) ou depois (9-, 5+, 13-).
                var acc = 0
                var j = i
                if s[j] == "#" || s[j] == "+" { acc = 1; j += 1 } else if s[j] == "b" || s[j] == "-" { acc = -1; j += 1 }
                let start = j
                while isDigit(j) { j += 1 }
                if start == j {
                    // "+" ou "-" sozinhos: aumentado/sem efeito.
                    if acc == 1 { fifth = 8 }
                    i = j
                    continue
                }
                let n = Int(String(s[start..<j]))!
                if j < s.count, s[j] == "+" || s[j] == "-", acc == 0 {
                    // "7+" é 7ª maior; "9-", "5+" alteram a nota.
                    if !(n == 7 && s[j] == "+") || isDigit(j + 1) {
                        acc = s[j] == "+" ? 1 : -1
                    } else {
                        seventh = 11
                        i = j + 1
                        continue
                    }
                    j += 1
                }
                switch mode {
                case .omit:
                    switch n {
                    case 3: third = nil
                    case 5: fifth = nil
                    default: extensions.remove(degree(n))
                    }
                case .sus:
                    third = nil
                    extensions.insert(n == 2 ? 2 : 5)
                case .add:
                    extensions.insert(degree(n) + acc)
                case .normal:
                    switch n {
                    case 7: if seventh != 11 { seventh = impliedMajorSeventh ? 11 : (dim ? 9 : 10) }
                    case 6: if acc == 0 { sixth = true } else { extensions.insert(8) }
                    case 5: if acc != 0 { fifth = 7 + acc } else { powerChord = true }
                    case 4: third = nil; extensions.insert(5)
                    case 2: extensions.insert(2)
                    case 9, 11, 13:
                        extensions.insert(degree(n) + acc)
                        if n == 11 && acc == 0 && depth == 0 { third = third == 3 ? 3 : nil }
                        if depth == 0 && acc == 0 { needsSeventh = true }
                    default: break
                    }
                }
                if mode == .sus { mode = .normal }
                i = j
            }
            else { i += 1 }
        }

        if needsSeventh && seventh == nil && !sixth { seventh = impliedMajorSeventh ? 11 : (dim ? 9 : 10) }
        if impliedMajorSeventh && seventh == nil { seventh = 11 }
        if powerChord && seventh == nil && extensions.isEmpty && !sixth { third = nil }

        var all: Set<Int> = [0]
        if let third { all.insert(third) }
        if let fifth { all.insert(fifth) }
        if sixth { all.insert(9) }
        if let seventh { all.insert(seventh) }
        all.formUnion(extensions)
        // Sem repetir a mesma classe de altura (por exemplo, 6ª e 13ª).
        var seen = Set<Int>()
        let intervals = all.sorted().filter { seen.insert($0 % 12).inserted }

        var optional = Set<Int>()
        if fifth == 7 && intervals.count >= 4 { optional.insert(7) }
        if fifth == 7 && extensions.contains(where: { $0 >= 13 }) && intervals.count >= 5 { optional.insert(7) }
        let bass = chord.bass?.semitone
        return ChordFormula(root: chord.root.semitone, intervals: intervals,
                            bass: bass == chord.root.semitone ? nil : bass, optional: optional)
    }

    private static func degree(_ n: Int) -> Int {
        switch n {
        case 2: 2
        case 9: 14
        case 4: 5
        case 11: 17
        case 6: 9
        case 13: 21
        case 3: 4
        case 5: 7
        case 7: 10
        default: 0
        }
    }
}

/// Um desenho de acorde no violão: uma casa por corda, da 6ª (Mi grave) para a 1ª (Mi agudo).
/// -1 = corda não tocada, 0 = solta.
public struct GuitarVoicing: Sendable, Equatable, CustomStringConvertible {
    public let frets: [Int]

    public init(_ frets: [Int]) { self.frets = frets }

    public var played: [Int] { frets.filter { $0 >= 0 } }
    public var fretted: [Int] { frets.filter { $0 > 0 } }

    /// Casa mais baixa pressionada (1 se só houver cordas soltas).
    public var baseFret: Int { fretted.min() ?? 1 }

    /// Pestana: cordas (índices 0 a 5) presas pelo indicador na casa mais baixa, ou nulo.
    public var barre: ClosedRange<Int>? {
        guard let f = fretted.min() else { return nil }
        let at = frets.indices.filter { frets[$0] == f }
        guard at.count >= 2, let from = at.first, let to = at.last else { return nil }
        // Entre as pontas, nenhuma corda solta ou abafada.
        if (from...to).contains(where: { frets[$0] < f }) { return nil }
        return from...to
    }

    public var description: String { frets.map { $0 < 0 ? "x" : $0 > 9 ? "(\($0))" : "\($0)" }.joined() }
}

/// Gera desenhos de acorde para violão em afinação padrão, sem tabela fixa.
public enum GuitarVoicer {
    /// Mi2, Lá2, Ré3, Sol3, Si3, Mi4 em MIDI.
    public static let standardTuning = [40, 45, 50, 55, 59, 64]
    static let maxFret = 15
    static let span = 3 // até 4 casas: base...base+3

    public static func voicings(_ formula: ChordFormula, max: Int = 6) -> [GuitarVoicing] {
        let pcs = formula.pitchClasses
        let required = formula.required
        let minStrings = pcs.count <= 2 ? 2 : min(4, Swift.max(3, required.count))
        var found: [[Int]: Double] = [:]
        for base in 0...(maxFret - span) {
            let options: [[Int]] = standardTuning.map { open in
                var o = [-1]
                if pcs.contains(floorMod(open, 12)) { o.append(0) }
                for f in Swift.max(1, base)...(base + span) where pcs.contains(floorMod(open + f, 12)) { o.append(f) }
                return o
            }
            var current = [Int](repeating: 0, count: 6)
            func dfs(_ s: Int) {
                if s == 6 {
                    guard let sc = score(current, formula, required, minStrings) else { return }
                    if let old = found[current], old <= sc { return }
                    found[current] = sc
                    return
                }
                for o in options[s] { current[s] = o; dfs(s + 1) }
            }
            dfs(0)
        }
        // Os melhores, preferindo variedade de posição no braço. Empates: ordem fixa pelas casas.
        let sorted = found.sorted { $0.value != $1.value ? $0.value < $1.value : $0.key.lexicographicallyPrecedes($1.key) }
            .map { GuitarVoicing($0.key) }
        var result: [GuitarVoicing] = []
        for v in sorted {
            if result.count >= max { break }
            if !result.contains(where: { similar($0, v) }) { result.append(v) }
        }
        return result
    }

    static func similar(_ a: GuitarVoicing, _ b: GuitarVoicing) -> Bool {
        a.baseFret == b.baseFret && zip(a.frets, b.frets).filter { $0 != $1 }.count <= 1
    }

    /// Pontuação (menor é melhor) ou nulo se o desenho não serve.
    static func score(_ frets: [Int], _ f: ChordFormula, _ required: Set<Int>, _ minStrings: Int) -> Double? {
        let playedIdx = frets.indices.filter { frets[$0] >= 0 }
        if playedIdx.count < minStrings { return nil }
        let notes = playedIdx.map { standardTuning[$0] + frets[$0] }
        // A nota mais grave precisa ser o baixo do acorde.
        if floorMod(notes[0], 12) != f.lowest { return nil }
        let pcs = Set(notes.map { floorMod($0, 12) })
        if !pcs.isSuperset(of: required) { return nil }

        let fretted = frets.filter { $0 > 0 }
        if let mx = fretted.max(), let mn = fretted.min(), mx - mn > span { return nil }
        // Cordas abafadas: só nas graves, mais no máximo uma no meio ou a 1ª.
        let firstPlayed = playedIdx.first!
        let lastPlayed = playedIdx.last!
        let innerMutes = (firstPlayed...lastPlayed).filter { frets[$0] < 0 }.count
        if innerMutes > 1 { return nil }
        let topMutes = 5 - lastPlayed
        if topMutes > (f.pitchClasses.count <= 2 ? 3 : 1) { return nil }

        // Dedos: notas fora da casa mais baixa, mais o indicador (que pode fazer pestana).
        let low = fretted.min()
        var fingers = 0
        if let low {
            let atLow = frets.indices.filter { frets[$0] == low }
            let barrePossible = atLow.count > 1 && !(atLow.first!...atLow.last!).contains { (0..<low).contains(frets[$0]) }
            fingers = barrePossible ? 1 + fretted.filter { $0 != low }.count : fretted.count
            if !barrePossible && atLow.count > 1 { fingers = fretted.count }
            // Pestana com cordas soltas entre as pontas não é tocável.
            if atLow.count > 1 && !barrePossible && fretted.count > 4 { return nil }
        }
        if fingers > 4 { return nil }

        let opens = frets.filter { $0 == 0 }.count
        let position = low ?? 0
        let missingOptional = f.pitchClasses.filter { !pcs.contains($0) }.count
        let bassMutes = firstPlayed
        var score = 0.0
        score += Double(position) * 0.9
        score += Double(bassMutes) * 0.9
        score += Double(innerMutes) * 2.5
        score += Double(topMutes) * 1.2
        score += Double(missingOptional) * 1.2
        score -= Double(playedIdx.count) * 0.6
        score -= Double(opens) * 0.35
        let spanUsed = (fretted.max() ?? 0) - (fretted.min() ?? 0)
        score += Double(spanUsed * spanUsed) * 0.3
        score += Double(fingers) * 0.25
        // Corda solta junto de notas presas longe: desenho estranho.
        let maxFret = fretted.max() ?? 0
        if opens > 0 && maxFret > 3 { score += Double(maxFret - 3) * 1.5 }
        // Abertura grande com a mão toda ocupada.
        if fingers == 4 && spanUsed >= 3 { score += 2.0 }
        // Nota presa mais grave que a pestana, numa casa acima dela.
        if let low {
            let atLow = frets.indices.filter { frets[$0] == low }
            if atLow.count > 1 && frets.indices.contains(where: { $0 < atLow.first! && frets[$0] > low }) { score += 2.0 }
        }
        // Quatro dedos sem pestana é mais difícil.
        if fingers == 4 && (low == nil || frets.filter { $0 == low }.count < 2) { score += 0.8 }
        return score
    }
}

/// Notas de um acorde no teclado, em MIDI (60 = Dó central), da mais grave para a mais aguda.
public struct KeyboardVoicing: Sendable, Equatable {
    public let notes: [Int]
    public let bassNote: Int?
    public var all: [Int] { (bassNote.map { [$0] } ?? []) + notes }
}

public enum KeyboardVoicer {
    /// O teclado do diagrama: duas oitavas, de Dó3 (48) a Si4 (71).
    public static let range = 48...71

    /// Cada nota uma vez, em posição fechada a partir da fundamental (baixo logo abaixo, quando
    /// houver), na oitava que deixa o desenho mais centralizado.
    public static func voicing(_ formula: ChordFormula) -> KeyboardVoicing {
        var seen = Set<Int>()
        let pcs = formula.intervals.map { floorMod(formula.root + $0, 12) }.filter { seen.insert($0).inserted }
        // A nota do baixo não se repete em cima (por exemplo, o Ré de Bb7M/D).
        let upper = pcs.dropFirst().filter { $0 != formula.bass }.sorted { floorMod($0 - formula.root, 12) < floorMod($1 - formula.root, 12) }
        func build(_ bassMidi: Int?, _ rootMidi: Int) -> KeyboardVoicing {
            KeyboardVoicing(notes: [rootMidi] + upper.map { rootMidi + floorMod($0 - formula.root, 12) }, bassNote: bassMidi)
        }
        var candidates: [KeyboardVoicing] = []
        for octave in 0...2 {
            let bass = formula.bass.map { range.lowerBound + $0 + 12 * octave }
            var root: Int
            if let bass, let fb = formula.bass {
                root = bass + floorMod(formula.root - fb, 12)
                if root == bass { root += 12 }
            } else {
                root = range.lowerBound + formula.root + 12 * octave
            }
            let v = build(bass, root)
            if v.all.min()! >= range.lowerBound && v.all.max()! <= range.upperBound { candidates.append(v) }
        }
        let center = Double(range.lowerBound + range.upperBound) / 2
        return candidates.min { abs(Double($0.all.min()! + $0.all.max()!) / 2 - center) < abs(Double($1.all.min()! + $1.all.max()!) / 2 - center) }
            ?? build(formula.bass.map { range.lowerBound + $0 }, range.lowerBound + formula.root)
    }
}

/// Monta um acorde somando intervalos, para a tela de consulta. O nome sai em notação
/// brasileira (C7M(9), Am7(11), D7(9-), F#m7(b5), G7(4), C5+, Bº7, D/F#).
public struct ChordBuilder: Sendable, Equatable {
    public enum Quality: Sendable, CaseIterable { case maior, menor, diminuto, meioDiminuto, aumentado, sus4, sus2 }
    public enum Seventh: Sendable { case menor, maior }
    public enum Alteration: Sendable {
        case justa, bemol, sustenido
        var mark: String { switch self { case .justa: ""; case .bemol: "-"; case .sustenido: "+" } }
    }

    public var root = "C"
    public var quality = Quality.maior
    public var seventh: Seventh?
    public var sixth = false
    public var ninth: Alteration?
    public var eleventh: Alteration?
    public var thirteenth: Alteration?
    public var bass: String?

    public init() {}

    /// Escolher a mesma qualidade de novo volta para maior (exceto maior e menor, que trocam a terça).
    public func withQuality(_ q: Quality) -> ChordBuilder {
        var c = self
        c.quality = (q == .maior || q == .menor) ? q : (quality == q ? .maior : q)
        return c
    }
    public func toggleSeventh(_ s: Seventh) -> ChordBuilder { var c = self; c.seventh = seventh == s ? nil : s; return c }
    public func toggleSixth() -> ChordBuilder { var c = self; c.sixth.toggle(); return c }
    public func toggleNinth(_ a: Alteration) -> ChordBuilder { var c = self; c.ninth = ninth == a ? nil : a; return c }
    public func toggleEleventh(_ a: Alteration) -> ChordBuilder { var c = self; c.eleventh = eleventh == a ? nil : a; return c }
    public func toggleThirteenth(_ a: Alteration) -> ChordBuilder { var c = self; c.thirteenth = thirteenth == a ? nil : a; return c }
    public func withBass(_ b: String?) -> ChordBuilder { var c = self; c.bass = b == root ? nil : b; return c }

    public var symbol: String {
        var out = root
        var ext: [String] = []
        if let n = ninth { ext.append("9" + n.mark) }
        if let e = eleventh { ext.append("11" + e.mark) }
        if let t = thirteenth { ext.append("13" + t.mark) }
        let hasSeventh = seventh != nil
        switch quality {
        case .maior: break
        case .menor: out += "m"
        case .diminuto: out += "º"
        case .meioDiminuto: out += "m"
        case .aumentado: if hasSeventh || sixth { ext.insert("5+", at: 0) } else { out += "5+" }
        case .sus4: if hasSeventh || sixth { ext.insert("4", at: 0) } else { out += "4" }
        case .sus2: out += "sus2"
        }
        if sixth { out += "6" }
        if quality == .meioDiminuto { out += "7"; ext.insert("b5", at: 0) }
        else if quality == .diminuto && seventh != nil { out += "7" }
        else if seventh == .menor { out += "7" }
        else if seventh == .maior { out += "7M" }
        if !ext.isEmpty { out += "(" + ext.joined(separator: ",") + ")" }
        if let bass { out += "/" + bass }
        return out
    }
}
