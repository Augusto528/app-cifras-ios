import Foundation

/// Divide uma cifra em colunas de altura parecida, para ler várias de uma vez no tablet.
///
/// Nunca separa o acorde da sua letra. Prefere quebrar entre seções; só quebra dentro de uma
/// seção quando ela é grande demais, e aí a continuação fica sem rótulo.
public enum SheetColumns {
    static let label = 1.0
    static let gap = 1.0

    public static func split(_ content: SongContent, columns: Int) -> [SongContent] {
        if columns <= 1 || content.sections.isEmpty { return [content] }
        let total = content.sections.reduce(0) { $0 + weight($1) }
        let target = total / Double(columns)
        var result: [[Section]] = [[]]
        var filled = 0.0

        func newColumn() {
            if result.count < columns, !result[result.count - 1].isEmpty {
                result.append([])
                filled = 0
            }
        }

        for section in content.sections {
            let w = weight(section)
            let room = target - filled
            if w <= room + target * 0.15 || result.count == columns || (section.lines.isEmpty && result[result.count - 1].isEmpty) {
                // Cabe inteira, passa pouco do alvo ou é só a etiqueta (parte recolhida): fica nesta coluna.
                result[result.count - 1].append(section)
                filled += w
            } else if w <= target || section.lines.isEmpty {
                // Caberia numa coluna nova: começa a próxima.
                newColumn()
                result[result.count - 1].append(section)
                filled += w
            } else {
                // Maior que uma coluna: divide pelas linhas.
                var lines = section.lines[...]
                var lbl = section.label
                while !lines.isEmpty {
                    let space = target - filled - (lbl != nil ? label : 0)
                    var used = 0.0
                    var count = 0
                    if result.count < columns {
                        while count < lines.count, used + lineWeight(lines[lines.startIndex + count]) <= space {
                            used += lineWeight(lines[lines.startIndex + count]); count += 1
                        }
                        if count == 0, result[result.count - 1].isEmpty { count = 1 }
                    } else {
                        count = lines.count
                    }
                    if count > 0 {
                        var part = section
                        part.label = lbl
                        part.lines = Array(lines.prefix(count))
                        result[result.count - 1].append(part)
                        filled += weight(part)
                        lines = lines.dropFirst(count)
                        while let f = lines.first, f.isBlank { lines = lines.dropFirst() }
                        lbl = nil
                    }
                    if !lines.isEmpty { newColumn() }
                }
            }
            if filled >= target, result.count < columns { newColumn() }
        }
        return result.filter { !$0.isEmpty }.map { var c = content; c.sections = $0; return c }
    }

    /// Cifra sem tablaturas, para várias colunas (elas costumam ser largas demais).
    /// Seções que só tinham tablatura somem.
    public static func withoutTabs(_ content: SongContent) -> SongContent {
        var c = content
        c.sections = content.sections.compactMap { section in
            let lines = section.lines.filter { !$0.isTab }
            let trimmed = ChordSheetTextParser.trimBlank(lines)
            if trimmed.isEmpty, section.lines.contains(where: \.isTab) { return nil }
            var s = section
            s.lines = trimmed
            return s
        }
        return c
    }

    static func weight(_ section: Section) -> Double {
        (section.label != nil ? label : 0) + gap + section.lines.reduce(0) { $0 + lineWeight($1) }
    }

    static func lineWeight(_ line: Line) -> Double {
        if case .chords(let l) = line, l.hasChords, l.hasLyrics { return 2 }
        return 1
    }
}

/// Partes recolhidas na tela da música: tocar na etiqueta (Refrão, Parte 1…) esconde as linhas
/// daquela parte. Só muda o que aparece; a cifra salva continua igual.
public enum SectionFolding {
    /// Numera as seções (0, 1, 2…) para a tela saber qual etiqueta foi tocada, mesmo em colunas.
    public static func keyed(_ content: SongContent) -> SongContent {
        var c = content
        c.sections = content.sections.enumerated().map { var s = $1; s.key = $0; return s }
        return c
    }

    /// Só seções com etiqueta podem ser recolhidas.
    public static func canFold(_ section: Section) -> Bool { !(section.label ?? "").isBlank }

    /// Cifra como aparece, com as linhas das partes recolhidas escondidas.
    public static func fold(_ content: SongContent, collapsed: Set<Int>) -> SongContent {
        if collapsed.isEmpty { return content }
        var c = content
        c.sections = content.sections.map { s in
            guard collapsed.contains(s.key), canFold(s) else { return s }
            var f = s
            f.lines = []
            return f
        }
        return c
    }

    /// Partes recolhidas como texto ("1,3") para o banco; nulo quando nenhuma.
    public static func encode(_ collapsed: Set<Int>) -> String? {
        let text = collapsed.filter { $0 >= 0 }.sorted().map(String.init).joined(separator: ",")
        return text.isEmpty ? nil : text
    }

    public static func decode(_ text: String?) -> Set<Int> {
        Set((text ?? "").splitKeepingEmpty(",").compactMap { Int($0.trimmed) }.filter { $0 >= 0 })
    }

    /// Troca a etiqueta da seção `index`. Etiqueta vazia não é aceita.
    public static func rename(_ content: SongContent, index: Int, label: String) -> SongContent {
        let clean = label.trimmed
        guard !clean.isEmpty, content.sections.indices.contains(index) else { return content }
        var c = content
        c.sections[index].label = clean
        return c
    }
}

/// Qual parte da lista de repertórios mostrar.
public enum SetlistWhen: Sendable { case all, upcoming, archived }

/// Repertórios separados para a tela: próximos (por data), sem data e arquivados.
public struct SetlistGroups: Sendable, Equatable {
    public var upcoming: [Setlist]
    public var undated: [Setlist]
    public var archived: [Setlist]

    public var isEmpty: Bool { upcoming.isEmpty && undated.isEmpty && archived.isEmpty }

    /// `today` em dias desde 1970-01-01. Um repertório de hoje ainda é "próximo".
    public static func of(_ setlists: [Setlist], today: Int64, query: String = "", show: SetlistWhen = .all) -> SetlistGroups {
        let words = TextNormalizer.normalize(query).words
        let found = setlists.filter { s in words.allSatisfy { TextNormalizer.normalize(s.name).contains($0) } }
        let name = { (s: Setlist) in TextNormalizer.normalize(s.name) }
        let upcoming = found.filter { ($0.eventDate ?? .min) >= today && $0.eventDate != nil }
            .sorted { ($0.eventDate!, name($0)) < ($1.eventDate!, name($1)) }
        let undated = found.filter { $0.eventDate == nil }.sorted { name($0) < name($1) }
        let archived = found.filter { $0.eventDate != nil && $0.eventDate! < today }
            .sorted { $0.eventDate! != $1.eventDate! ? $0.eventDate! > $1.eventDate! : name($0) < name($1) }
        switch show {
        case .all: return SetlistGroups(upcoming: upcoming, undated: undated, archived: archived)
        case .upcoming: return SetlistGroups(upcoming: upcoming, undated: [], archived: [])
        case .archived: return SetlistGroups(upcoming: [], undated: [], archived: archived)
        }
    }

    /// Os que ainda podem receber músicas: de hoje em diante, por data, e depois os sem data.
    public static func active(_ setlists: [Setlist], today: Int64) -> [Setlist] {
        let g = of(setlists, today: today)
        return g.upcoming + g.undated
    }

    /// "Faltam 9 dias"; nulo para hoje, amanhã (a data já diz) e dias que passaram.
    public static func countdown(_ day: Int64, today: Int64) -> String? {
        day - today >= 2 ? "Faltam \(day - today) dias" : nil
    }

    /// "1h 05min", "45 min"; nulo quando nenhuma música tem duração.
    public static func duration(_ totalSeconds: Int) -> String? {
        if totalSeconds <= 0 { return nil }
        let minutes = (totalSeconds + 30) / 60
        return minutes >= 60 ? String(format: "%dh %02dmin", minutes / 60, minutes % 60) : "\(minutes) min"
    }
}

extension SongContent {
    /// "Só a letra": sem acordes, sem tablaturas e sem linhas que eram só de acordes.
    public var lyricsOnly: SongContent {
        var c = self
        c.sections = sections.map { s in
            var out = s
            out.lines = s.lines.compactMap { line in
                switch line {
                case .tab: return nil
                case .comment: return line
                case .chords(let l):
                    if l.hasChords && !l.hasLyrics { return nil }
                    let text = l.segments.map(\.lyric).joined()
                    return .chords(ChordLyricLine(segments: text.isEmpty ? [] : [Segment(lyric: text)]))
                }
            }
            return out
        }
        return c
    }
}
