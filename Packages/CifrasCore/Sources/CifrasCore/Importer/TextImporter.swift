import Foundation

/// Rascunho de uma cifra importada, mostrado para revisão antes de salvar.
public struct ImportDraft: Sendable, Equatable {
    public var title: String
    public var artist: String
    public var key: String
    public var capo: Int
    public var tuning: String
    public var body: String
    public var sourceUrl: String?
    public var listenUrl: String?

    public init(title: String = "", artist: String = "", key: String = "", capo: Int = 0, tuning: String = "",
                body: String = "", sourceUrl: String? = nil, listenUrl: String? = nil) {
        self.title = title; self.artist = artist; self.key = key; self.capo = capo
        self.tuning = tuning; self.body = body; self.sourceUrl = sourceUrl; self.listenUrl = listenUrl
    }
}

/// Importa uma cifra colada como texto. Reconhece título e artista nas primeiras linhas, tom,
/// capotraste, afinação, seções e acordes, e devolve um rascunho para revisão.
public enum TextImporter {
    /// Linhas que sites costumam incluir ao copiar e que não fazem parte da música.
    static let noise = Rx(
        #"^\s*(cifra club|cifraclub|www\.|https?://|imprimir|compartilhar|exibir cifra|"#
            + #"simplificar cifra|auto rolagem|composição de|colaboração e revisão|"#
            + #"\d+\s+exibições|ver vídeo|videoaula).*$"#,
        ignoreCase: true
    )
    /// Linha "Ouvir: <link>" que o navegador do app acrescenta quando a página tem um vídeo.
    static let listen = Rx(#"^\s*ouvir\s*:\s*(https?://\S+)\s*$"#, ignoreCase: true)

    public static func `import`(_ text: String, sourceUrl: String? = nil) -> ImportDraft {
        let all = ChordSheetTextParser.normalizeText(text).kotlinLines
        let listenUrl = all.lazy.compactMap { listen.matchEntire($0)?[1] }.first
        let cleaned = all.filter { !noise.matches($0) && !listen.matches($0) }.joined(separator: "\n")
        let parsed = ChordSheetTextParser.parse(dropPageJunk(cleaned), detectHeader: true)
        let (title, artist): (String, String) = switch parsed.headerLines.count {
        case 0: ("", "")
        case 1: splitTitleArtist(parsed.headerLines[0])
        default: (parsed.headerLines[0], parsed.headerLines[1])
        }
        return ImportDraft(
            title: LyricCase.title(title.trimmed),
            artist: artist.trimmed,
            key: parsed.key ?? "",
            capo: parsed.capo ?? 0,
            tuning: parsed.tuning ?? "",
            body: LyricCase.apply(ChordSheetFormatter.format(WrappedChordLines.merge(parsed.content))),
            sourceUrl: sourceUrl,
            listenUrl: listenUrl
        )
    }

    static let bracketStart = Rx(#"^\s*\[[^\]]{1,40}\]"#)
    static let keyStart = Rx(#"^\s*tom\s*:"#, ignoreCase: true)

    /// Com "Selecionar tudo" na página, antes da cifra vêm menus e avisos. Se houver muitas linhas
    /// antes do primeiro acorde, seção ou "Tom:", elas saem, exceto as duas curtas logo acima.
    static func dropPageJunk(_ text: String) -> String {
        let lines = text.kotlinLines
        guard let firstMusic = lines.firstIndex(where: { line in
            ChordSheetTextParser.isChordLine(line) || bracketStart.containsMatch(in: line) || keyStart.containsMatch(in: line)
        }), firstMusic > 0 else { return text }
        let before = lines[0..<firstMusic].filter(\.isNotBlank)
        if before.count <= 3 { return text }
        let header = before.suffix(2).filter { $0.trimmed.count <= 60 }
        return (header + [""] + lines[firstMusic...]).joined(separator: "\n")
    }

    static let titleArtistSeparator = Rx(#"\s+[-–—]\s+"#)

    /// "Título - Artista" numa linha só.
    static func splitTitleArtist(_ line: String) -> (String, String) {
        let ns = line as NSString
        guard let g = titleArtistSeparator.find(line) else { return (line, "") }
        let r = ns.range(of: g[0])
        return (ns.substring(to: r.location), ns.substring(from: r.location + r.length))
    }

    /// Tom válido no editor e na importação ("Use um tom como C, F#, Bb ou Am").
    public static func isValidKey(_ key: String) -> Bool { Transposer.parseKey(key) != nil }
}

/// Música da biblioteca que parece ser a mesma: primeiro título e artista iguais; depois o mesmo
/// título quando um dos dois não tem artista, ou quando o artista foi escrito diferente
/// ("Legião" e "Legião Urbana").
public func findDuplicate(in library: [SongSummary], title: String, artist: String) -> SongSummary? {
    let t = TextNormalizer.normalize(title)
    let a = TextNormalizer.normalize(artist)
    if t.isEmpty { return nil }
    let sameTitle = library.filter { TextNormalizer.normalize($0.title) == t }
    return sameTitle.first { TextNormalizer.normalize($0.artist) == a }
        ?? sameTitle.first {
            let other = TextNormalizer.normalize($0.artist)
            return a.isEmpty || other.isEmpty || other.hasPrefix(a) || a.hasPrefix(other)
        }
}

/// Uma palavra lida na imagem, com a caixa onde ela está (em pixels, y cresce para baixo).
public struct OcrWord: Sendable, Equatable {
    public var text: String
    public var left: Int, top: Int, right: Int, bottom: Int

    public init(text: String, left: Int, top: Int, right: Int, bottom: Int) {
        self.text = text; self.left = left; self.top = top; self.right = right; self.bottom = bottom
    }

    var height: Int { bottom - top }
    var centerY: Double { Double(top + bottom) / 2 }
}

/// Remonta o texto de uma foto de cifra mantendo os acordes sobre a sílaba certa: palavras da
/// mesma altura viram uma linha, e cada uma vai para a coluna da sua posição na imagem.
public enum OcrLayout {
    public static func toText(_ words: [OcrWord]) -> String {
        let clean = words.filter { $0.text.isNotBlank && $0.height > 0 && $0.right > $0.left }
        if clean.isEmpty { return "" }
        let lineHeight = median(clean.map { Double($0.height) })
        // Largura de um caractere: mediana entre as palavras maiores (letra), mais estável.
        let samples = clean.filter { $0.text.count >= 3 }
        let charWidth = max(median((samples.isEmpty ? clean : samples).map { Double($0.right - $0.left) / Double($0.text.count) }), 1)
        let left = clean.map(\.left).min()!

        var rows: [[OcrWord]] = []
        for w in clean.sorted(by: { $0.centerY < $1.centerY }) {
            if let row = rows.last {
                let avg = row.map(\.centerY).reduce(0, +) / Double(row.count)
                if abs(avg - w.centerY) < lineHeight * 0.5 { rows[rows.count - 1].append(w); continue }
            }
            rows.append([w])
        }

        var out = ""
        var lastBottom: Int?
        for row in rows {
            let top = row.map(\.top).min()!
            // Espaço grande entre linhas: linha em branco (troca de parte).
            if let lastBottom, Double(top - lastBottom) > lineHeight * 1.2 { out += "\n" }
            var line = ""
            for w in row.sorted(by: { $0.left < $1.left }) {
                let col = Int((Double(w.left - left) / charWidth).rounded())
                let minCol = line.isEmpty ? 0 : line.count + 1
                line += String(repeating: " ", count: max(max(col, minCol) - line.count, 0))
                line += w.text
            }
            out += line.trimmedEnd + "\n"
            lastBottom = row.map(\.bottom).max()
        }
        return out.trimmedEnd
    }

    static func median(_ values: [Double]) -> Double {
        let s = values.sorted()
        return s.isEmpty ? 0 : s[s.count / 2]
    }
}

extension ImportDraft {
    /// Monta a música a salvar (porta de `ImportViewModel.persist`). Com `previous`, substitui a música
    /// que já existe mantendo id, favorito, contagem, versão, partitura e anotações.
    public func makeSong(previous: Song? = nil, versionOf: String? = nil, groupId: String? = nil, folderId: String? = nil,
                         now: Int64, newId: String = UUID().uuidString) -> Song {
        let parsed = ChordSheetTextParser.parse(body)
        var s = Song(id: previous?.id ?? newId, title: title.trimmed, artist: artist.trimmed,
                     originalKey: key.trimmed.isEmpty ? parsed.key : key.trimmed,
                     tuning: tuning.trimmed.isEmpty ? nil : tuning.trimmed,
                     capo: min(max(capo, 0), 12), content: parsed.content,
                     createdAt: previous?.createdAt ?? now, updatedAt: now, isFavorite: previous?.isFavorite ?? false)
        s.scrollSpeed = previous?.scrollSpeed
        s.notes = previous?.notes ?? ""
        s.bpm = previous?.bpm
        s.durationSeconds = previous?.durationSeconds
        s.lastOpenedAt = previous?.lastOpenedAt
        let listen = (listenUrl ?? "").trimmed
        s.listenUrl = listen.isEmpty ? previous?.listenUrl : listen
        s.playCount = previous?.playCount ?? 0
        s.lastPlayedAt = previous?.lastPlayedAt
        s.versionGroup = previous?.versionGroup ?? versionOf
        s.versionName = previous?.versionName ?? versionOf.map { _ in "Importada" }
        s.scoreId = previous?.scoreId
        s.groupId = previous?.groupId ?? groupId
        s.audioFile = previous?.audioFile
        s.ink = previous?.ink ?? SongInk()
        s.folderIds = previous?.folderIds ?? folderId.map { [$0] } ?? []
        return s
    }
}
