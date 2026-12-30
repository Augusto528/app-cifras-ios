/// Resultado da leitura de uma cifra em texto puro.
public struct ParsedChordSheet: Sendable, Equatable {
    public var content: SongContent
    public var key: String?
    public var capo: Int?
    public var tuning: String?
    /// Linhas antes da cifra, candidatas a título e artista (usadas na importação).
    public var headerLines: [String]
}

/// Converte uma cifra no formato "acordes sobre a letra" em `SongContent`.
///
/// - Linhas só de acordes são combinadas com a linha de letra logo abaixo, usando a coluna de
///   cada acorde para saber em que sílaba ele cai.
/// - "[Intro]", "[Refrão]", "Refrão:", "Solo:" etc. abrem seções. Texto depois de "[Intro]" na
///   mesma linha vira a primeira linha da seção.
/// - "Tom: G", "Capo na 2ª casa", "Afinação: ..." viram metadados.
/// - Linhas de tablatura (E|--3--|) são preservadas como estão.
public enum ChordSheetTextParser {
    static let bracketHeader = Rx(#"^\s*\[([^\]]{1,40})\]\s*(.*)$"#)
    static let plainHeader = Rx(
        #"^\s*(intro(?:dução)?|introducao|refrão|refrao|pré[- ]?refrão|pre[- ]?refrao|ponte|solo|"#
            + #"verso(?:\s*\d+)?|estrofe(?:\s*\d+)?|(?:primeira|segunda|terceira|quarta)\s+parte|"#
            + #"\d+ª\s+parte|parte\s*\d+|coro|final|outro|interlúdio|interludio|chorus|verse(?:\s*\d+)?|"#
            + #"bridge|pre[- ]?chorus|instrumental|riff|base|obs(?:ervação|ervacao)?)\s*:?\s*$"#,
        ignoreCase: true
    )
    /// "Intro: G D Em C" ou "Solo - A E": rótulo seguido de acordes na mesma linha.
    static let inlineHeader = Rx(
        #"^\s*(intro(?:dução|ducao)?|solo|riff|final|interlúdio|interludio|instrumental|ponte|refrão|refrao|base|outro)\s*[:\-–]\s*(.+)$"#,
        ignoreCase: true
    )
    static let keyLine = Rx(#"^\s*tom\s*:\s*([A-G][#b♯♭]?m?)\b.*$"#, ignoreCase: true)
    static let capoLine = Rx(
        #"^\s*capo(?:traste)?\s*(?:na|no|:)?\s*(\d{1,2})\s*(?:ª|a|º)?\s*(?:casa|traste)?.*$"#,
        ignoreCase: true
    )
    static let capoNone = Rx(#"^\s*(sem\s+capo(?:traste)?|capo(?:traste)?\s*:\s*(não|nao|sem|-)).*$"#, ignoreCase: true)
    static let tuningLine = Rx(#"^\s*afina(?:ção|cao)\s*:\s*(.+)$"#, ignoreCase: true)
    static let tabLine = Rx(#"^\s*[EADGBe]\s?[|:][-0-9|hpbrx/\\~^().sv* ]+$"#)
    /// Tokens que podem aparecer em linhas de acordes sem serem acordes.
    static let chordLineExtras = Rx(#"^(\||\|\||-+|/|%|\(?\d+x\)?|\(?x\d+\)?|\(|\)|:|N\.?C\.?|\.\.\.?)$"#, ignoreCase: true)

    /// - Parameter detectHeader: separa linhas curtas no topo como possíveis título e artista
    ///   (útil na importação). No editor fica falso para não perder letra.
    public static func parse(_ text: String, detectHeader: Bool = false) -> ParsedChordSheet {
        let rawLines = normalizeText(text).splitKeepingEmpty("\n")

        var key: String?
        var capo: Int?
        var tuning: String?
        var headerLines: [String] = []
        var bodyStarted = !detectHeader

        var sections: [Section] = []
        var currentType = SectionType.other
        var currentLabel: String?
        var currentLines: [Line] = []

        func flushSection() {
            let trimmed = trimBlank(currentLines)
            if !trimmed.isEmpty || currentLabel != nil {
                sections.append(Section(type: currentType, label: currentLabel, lines: collapseBlankRuns(trimmed)))
            }
            currentLines = []
        }

        func startSection(_ label: String) {
            flushSection()
            currentLabel = label.trimmed
            currentType = sectionType(for: label)
        }

        var i = 0
        while i < rawLines.count {
            let line = rawLines[i].trimmedEnd

            // Metadados
            if let g = keyLine.matchEntire(line) { key = normalizeKey(g[1]); i += 1; continue }
            if capoNone.matches(line) { capo = 0; i += 1; continue }
            if let g = capoLine.matchEntire(line) { capo = Int(g[1]); i += 1; continue }
            if let g = tuningLine.matchEntire(line) { tuning = g[1].trimmed; i += 1; continue }

            // Cabeçalhos de seção
            if let g = bracketHeader.matchEntire(line), !isChordLine(line) {
                bodyStarted = true
                startSection(g[1])
                let rest = g[2]
                if rest.isNotBlank {
                    // A parte depois de "[Intro]" mantém sua coluna para alinhar com a próxima linha.
                    let padded = String(repeating: " ", count: line.count - rest.count) + rest
                    i = consumeLine(padded, rawLines, i, &currentLines)
                } else {
                    i += 1
                }
                continue
            }
            if let g = inlineHeader.matchEntire(line), isChordLine(g[2]) {
                bodyStarted = true
                startSection(g[1])
                let rest = g[2]
                let padded = String(repeating: " ", count: line.count - rest.count) + rest
                i = consumeLine(padded, rawLines, i, &currentLines)
                continue
            }
            if plainHeader.matches(line) {
                bodyStarted = true
                var label = line.trimmed
                while label.hasSuffix(":") { label.removeLast() }
                startSection(label.trimmed)
                i += 1
                continue
            }

            // Texto antes do início da cifra: possíveis título e artista.
            if !bodyStarted {
                if line.isBlank { i += 1; continue }
                if !isChordLine(line), !tabLine.matches(line), headerLines.count < 2, looksLikeHeader(line) {
                    headerLines.append(line.trimmed)
                    i += 1
                    continue
                }
                bodyStarted = true
            }

            i = consumeLine(line, rawLines, i, &currentLines)
        }
        flushSection()

        return ParsedChordSheet(
            content: SongContent(sections: sections), key: key, capo: capo, tuning: tuning, headerLines: headerLines
        )
    }

    /// Texto copiado de sites traz espaços "especiais" e caracteres invisíveis; eles viram espaços
    /// comuns (ou somem) para não esconder acordes.
    public static func normalizeText(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        var previousCR = false
        for s in text.unicodeScalars {
            if s == "\n" && previousCR { previousCR = false; continue }
            previousCR = s == "\r"
            switch s.value {
            case 0x0D: out.append("\n")
            case 0x09: out.append(contentsOf: "    ".unicodeScalars)
            case 0x00A0, 0x1680, 0x2000...0x200A, 0x202F, 0x205F, 0x3000: out.append(" ")
            case 0x200B...0x200D, 0x2060, 0xFEFF: break
            default: out.append(s)
            }
        }
        return String(out)
    }

    /// Interpreta a linha `index` (já em `line`) e, se for de acordes, também a letra seguinte.
    static func consumeLine(_ line: String, _ rawLines: [String], _ index: Int, _ out: inout [Line]) -> Int {
        if line.isBlank {
            out.append(.blank)
            return index + 1
        }
        if tabLine.matches(line) {
            out.append(.tab(line))
            return index + 1
        }
        if isChordLine(line) {
            let next = index + 1 < rawLines.count ? rawLines[index + 1].trimmedEnd : nil
            if let next, next.isNotBlank, !isChordLine(next), !tabLine.matches(next), !plainHeader.matches(next),
               bracketHeader.matchEntire(next) == nil, !isInlineHeader(next), !isMetadata(next) {
                out.append(.chords(merge(line, next)))
                return index + 2
            }
            out.append(.chords(merge(line, "")))
            return index + 1
        }
        out.append(.chords(ChordLyricLine(segments: [Segment(chord: nil, lyric: line)])))
        return index + 1
    }

    /// "Solo: A E": começa outra seção, não é a letra dos acordes de cima.
    static func isInlineHeader(_ line: String) -> Bool { inlineHeader.matchEntire(line).map { isChordLine($0[2]) } ?? false }

    static func isMetadata(_ line: String) -> Bool {
        keyLine.matches(line) || capoLine.matches(line) || capoNone.matches(line) || tuningLine.matches(line)
    }

    /// Linha de acordes: ao menos um acorde e todos os outros tokens são marcações.
    public static func isChordLine(_ line: String) -> Bool {
        let tokens = line.words
        if tokens.isEmpty { return false }
        var chords = 0
        for token in tokens {
            let cleaned = token.trimming(["(", ")", "*", "|", ","])
            // Primeiro o token inteiro: "A7(9)" e "Am(7M)" terminam com parênteses do próprio acorde.
            if ChordParser.isChord(token) { chords += 1 }
            else if !cleaned.isEmpty, ChordParser.isChord(cleaned) { chords += 1 }
            else if chordLineExtras.matches(token) { continue }
            else if bracketedChords(token) { chords += 1 }
            else { return false }
        }
        return chords > 0
    }

    /// "(G/B-C)" ou "G-D".
    static func bracketedChords(_ token: String) -> Bool {
        let parts = token.trimming(["(", ")"]).splitKeepingEmpty("-").filter { !$0.isEmpty }
        return parts.count > 1 && parts.allSatisfy(ChordParser.isChord)
    }

    /// Junta a linha de acordes com a letra. Cada acorde abre um segmento com a letra da sua
    /// coluna até a coluna do próximo acorde.
    public static func merge(_ chordLine: String, _ lyricLine: String) -> ChordLyricLine {
        let chars = Array(chordLine)
        var positions: [(Int, String)] = []
        var c = 0
        while c < chars.count {
            if chars[c].isWhitespace { c += 1; continue }
            let start = c
            while c < chars.count, !chars[c].isWhitespace { c += 1 }
            positions.append((start, String(chars[start..<c])))
        }
        if positions.isEmpty { return ChordLyricLine(segments: [Segment(chord: nil, lyric: lyricLine)]) }

        let width = max(lyricLine.count, positions.last!.0 + 1)
        let lyric = Array(lyricLine.padEnd(width))
        var segments: [Segment] = []
        let firstCol = positions[0].0
        if firstCol > 0 {
            segments.append(Segment(chord: nil, lyric: String(lyric[0..<firstCol])))
        }
        for (idx, (col, symbol)) in positions.enumerated() {
            let end = idx + 1 < positions.count ? positions[idx + 1].0 : width
            segments.append(Segment(chord: symbol, lyric: String(lyric[col..<end])))
        }
        // Remove espaços sobrando no fim da linha.
        segments[segments.count - 1].lyric = segments[segments.count - 1].lyric.trimmedEnd
        return ChordLyricLine(segments: segments)
    }

    /// Linhas curtas no topo, antes de qualquer acorde ou seção, costumam ser título e artista.
    static func looksLikeHeader(_ line: String) -> Bool { line.trimmed.count <= 60 }

    static func trimBlank(_ lines: [Line]) -> [Line] {
        var l = lines[...]
        while let f = l.first, f.isBlank { l.removeFirst() }
        while let last = l.last, last.isBlank { l.removeLast() }
        return Array(l)
    }

    static func collapseBlankRuns(_ lines: [Line]) -> [Line] {
        var out: [Line] = []
        for line in lines {
            if line.isBlank, out.last?.isBlank == true { continue }
            out.append(line)
        }
        return out
    }

    static func normalizeKey(_ raw: String) -> String {
        raw.trimmed.firstUppercased.replacingOccurrences(of: "♯", with: "#").replacingOccurrences(of: "♭", with: "b")
    }

    public static func sectionType(for label: String) -> SectionType {
        let l = label.lowercased().trimmed
        if l.hasPrefix("intro") { return .intro }
        if (l.contains("pré") && l.contains("refr")) || l.contains("pre-refr") || l.contains("pre refr")
            || l.contains("pre-chorus") || l.contains("pre chorus") { return .preChorus }
        if l.contains("refr") || l.hasPrefix("coro") || l.hasPrefix("chorus") { return .chorus }
        if l.hasPrefix("ponte") || l.hasPrefix("bridge") { return .bridge }
        if l.hasPrefix("solo") || l.hasPrefix("riff") || l.hasPrefix("tab") { return .solo }
        if l.hasPrefix("interl") || l.hasPrefix("instrumental") { return .interlude }
        if l.hasPrefix("final") || l.hasPrefix("outro") { return .outro }
        if l.hasPrefix("obs") || l.hasPrefix("nota") { return .note }
        if l.hasPrefix("verso") || l.hasPrefix("estrofe") || l.contains("parte") || l.hasPrefix("verse") || l.hasPrefix("base") {
            return .verse
        }
        return .other
    }
}

/// Caminho inverso: `SongContent` de volta para texto "acordes sobre a letra" (editor).
/// `ChordSheetTextParser.parse` aplicado ao resultado reconstrói o mesmo conteúdo.
public enum ChordSheetFormatter {
    public static func format(_ content: SongContent, chordTransform: (String) -> String = { $0 }) -> String {
        var out: [String] = []
        for (index, section) in content.sections.enumerated() {
            if index > 0 { out.append("") }
            if let label = section.label { out.append("[\(label)]") }
            for line in section.lines { out.append(contentsOf: formatLine(line, chordTransform: chordTransform)) }
        }
        return out.joined(separator: "\n").trimmedEnd
    }

    public static func formatLine(_ line: Line, chordTransform: (String) -> String = { $0 }) -> [String] {
        switch line {
        case .tab(let t), .comment(let t): return [t]
        case .chords(let l): return formatChordLine(l, chordTransform)
        }
    }

    static func formatChordLine(_ line: ChordLyricLine, _ chordTransform: (String) -> String) -> [String] {
        if line.segments.isEmpty { return [""] }
        if !line.hasChords { return [line.segments.map(\.lyric).joined().trimmedEnd] }

        var chords = ""
        var lyrics = ""
        var chordsCount = 0
        var lyricsCount = 0
        for segment in line.segments {
            if let chord = segment.chord.map(chordTransform) {
                // O acorde começa na coluna da sílaba e não encosta no anterior.
                if chordsCount > 0 && chordsCount >= lyricsCount {
                    let gap = chordsCount + 1 - lyricsCount
                    lyrics += String(repeating: " ", count: gap); lyricsCount += gap
                }
                if chordsCount < lyricsCount {
                    chords += String(repeating: " ", count: lyricsCount - chordsCount); chordsCount = lyricsCount
                }
                chords += chord; chordsCount += chord.count
            }
            lyrics += segment.lyric; lyricsCount += segment.lyric.count
        }
        let lyricText = lyrics.trimmedEnd
        return lyricText.isBlank ? [chords.trimmedEnd] : [chords.trimmedEnd, lyricText]
    }
}

/// Sites em tela estreita quebram linhas longas de acordes em várias linhas de um ou dois
/// acordes ("torre"). Aqui essas sequências voltam a ser uma linha só.
public enum WrappedChordLines {
    static let minRun = 3
    static let maxChordsPerLine = 2

    public static func merge(_ content: SongContent) -> SongContent {
        var c = content
        c.sections = content.sections.map { var s = $0; s.lines = mergeLines($0.lines); return s }
        return c
    }

    static func mergeLines(_ lines: [Line]) -> [Line] {
        var out: [Line] = []
        var i = 0
        while i < lines.count {
            var j = i
            while j < lines.count, isShortChordOnly(lines[j]) { j += 1 }
            if j - i >= minRun {
                let run = lines[i..<j].compactMap { if case .chords(let l) = $0 { l } else { nil } }
                out.append(.chords(join(run)))
                i = j
            } else {
                out.append(lines[i])
                i += 1
            }
        }
        return out
    }

    static func isShortChordOnly(_ line: Line) -> Bool {
        guard case .chords(let l) = line else { return false }
        return l.hasChords && !l.hasLyrics && l.segments.filter { $0.chord != nil }.count <= maxChordsPerLine
    }

    static func join(_ run: [ChordLyricLine]) -> ChordLyricLine {
        // Mantém o recuo da primeira linha (por exemplo, depois de "[Intro]").
        let indent = run.first?.segments.first.flatMap { $0.chord == nil ? $0 : nil }
        let chords = run.flatMap { $0.segments.compactMap(\.chord) }
        return ChordLyricLine(segments: (indent.map { [$0] } ?? []) + chords.map { Segment(chord: $0, lyric: String(repeating: " ", count: $0.count + 2)) })
    }
}
