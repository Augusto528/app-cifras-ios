import Foundation

/// Como a cifra estava antes de uma edição, para poder voltar.
public struct SongHistoryEntry: Sendable, Equatable, Codable, Identifiable {
    public var id: String
    public var songId: String
    public var savedAt: Int64
    public var title: String
    public var artist: String
    public var originalKey: String?
    public var content: SongContent

    public init(id: String = UUID().uuidString, songId: String, savedAt: Int64, title: String, artist: String,
                originalKey: String?, content: SongContent) {
        self.id = id; self.songId = songId; self.savedAt = savedAt; self.title = title
        self.artist = artist; self.originalKey = originalKey; self.content = content
    }

    public init(of song: Song, at now: Int64) {
        self.init(songId: song.id, savedAt: now, title: song.title, artist: song.artist,
                  originalKey: song.originalKey, content: song.content)
    }
}

public enum SongHistoryLog {
    public static let keep = 20

    /// Guarda a versão anterior antes de uma edição que mudou algo; mantém as 20 últimas por música.
    public static func record(_ old: Song, replacedBy new: Song, in log: [SongHistoryEntry], now: Int64) -> [SongHistoryEntry] {
        guard old.content != new.content || old.title != new.title || old.artist != new.artist
                || old.originalKey != new.originalKey else { return log }
        var out = log + [SongHistoryEntry(of: old, at: now)]
        let mine = out.filter { $0.songId == old.id }.sorted { $0.savedAt < $1.savedAt }
        let drop = Set(mine.dropLast(keep).map(\.id))
        out.removeAll { drop.contains($0.id) }
        return out
    }

    /// Edições de uma música, da mais nova para a mais antiga.
    public static func entries(of songId: String, in log: [SongHistoryEntry]) -> [SongHistoryEntry] {
        log.filter { $0.songId == songId }.sorted { $0.savedAt > $1.savedAt }
    }
}

/// Repertório com data em que a música entrou.
public struct SongEvent: Sendable, Equatable {
    public var name: String
    public var day: Int64
}

public enum RelativeDays {
    /// "hoje", "ontem", "há 5 dias", "há 2 semanas", "há 3 meses", "há 1 ano".
    public static func ago(_ days: Int64) -> String {
        switch days {
        case ..<1: return "hoje"
        case 1: return "ontem"
        case 2..<14: return "há \(days) dias"
        case 14..<60: return "há \(days / 7) semanas"
        case 60..<365: return "há \(days / 30) meses"
        default: return days < 730 ? "há 1 ano" : "há \(days / 365) anos"
        }
    }
}

extension LibraryData {
    /// Repertórios passados (data antes de hoje) em que a música entrou, do mais recente ao mais antigo.
    public func events(of songId: String, today: Int64) -> [SongEvent] {
        setlists.compactMap { s -> SongEvent? in
            guard let day = s.eventDate, day < today,
                  s.items.contains(where: { $0.kind == .song(songId) }) else { return nil }
            return SongEvent(name: s.name, day: day)
        }.sorted { $0.day > $1.day }
    }

    // MARK: Versões

    /// Todas as versões da música (a principal primeiro).
    public func versions(of songId: String) -> [Song] {
        guard let song = songs.first(where: { $0.id == songId }) else { return [] }
        let root = song.versionRoot
        return songs.filter { $0.versionRoot == root }.sorted {
            ($0.versionGroup == nil ? 0 : 1, $0.createdAt) < ($1.versionGroup == nil ? 0 : 1, $1.createdAt)
        }
    }

    /// Copia a música como outra versão da mesma.
    @discardableResult
    public mutating func newVersion(of songId: String, name: String, newId: String = UUID().uuidString, now: Int64) -> String? {
        guard let source = songs.first(where: { $0.id == songId }) else { return nil }
        var copy = source
        copy.id = newId
        copy.versionGroup = source.versionRoot
        copy.versionName = name.trimmingCharacters(in: .whitespaces).nilIfEmpty
        copy.createdAt = now; copy.updatedAt = now
        copy.playCount = 0; copy.lastPlayedAt = nil; copy.lastOpenedAt = nil
        songs.append(copy)
        return newId
    }

    public mutating func renameVersion(_ songId: String, to name: String) {
        if let i = songs.firstIndex(where: { $0.id == songId }) {
            songs[i].versionName = name.trimmingCharacters(in: .whitespaces).nilIfEmpty
        }
    }

    /// Torna esta versão a principal: as outras passam a apontar para ela.
    public mutating func makeMainVersion(_ songId: String) {
        guard let song = songs.first(where: { $0.id == songId }), let oldRoot = song.versionGroup else { return }
        for i in songs.indices where songs[i].versionRoot == oldRoot {
            songs[i].versionGroup = songs[i].id == songId ? nil : songId
        }
    }

    /// Troca a música de um item de repertório por outra versão; o tom e o capo do item voltam ao da versão.
    public mutating func chooseVersion(setlist id: String, item index: Int, songId: String, now: Int64) {
        updateSetlist(id, now: now) { s in
            guard s.items.indices.contains(index), case .song = s.items[index].kind else { return }
            s.items[index].kind = .song(songId)
            s.items[index].transposeSteps = nil
            s.items[index].playCapo = nil
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Conteúdo pronto para o PDF: cada linha com o seu tipo e o tamanho da fonte monoespaçada.
public enum ExportLayout {
    public enum Kind: Sendable, Equatable { case title, subtitle, label, chords, lyric, tab, comment, blank, index }
    public struct Row: Sendable, Equatable { public var text: String; public var kind: Kind }

    public static let pageWidth = 595.0, pageHeight = 842.0, margin = 42.0

    /// Linhas do PDF: cabeçalho (título, artista, tom) e a cifra já no tom mostrado (`shown`), ou só a letra.
    public static func rows(title: String, artist: String, info: String, shown: SongContent, lyricsOnly: Bool) -> [Row] {
        var out: [Row] = [Row(text: title, kind: .title)]
        if artist.isNotBlank { out.append(Row(text: artist, kind: .subtitle)) }
        if info.isNotBlank { out.append(Row(text: info, kind: .subtitle)) }
        out.append(Row(text: "", kind: .blank))
        let content = lyricsOnly ? shown.lyricsOnly : shown
        for (i, section) in content.sections.enumerated() {
            if i > 0 { out.append(Row(text: "", kind: .blank)) }
            if let label = section.label { out.append(Row(text: label, kind: .label)) }
            for line in section.lines {
                switch line {
                case .tab(let t): out.append(Row(text: t, kind: .tab))
                case .comment(let t): out.append(Row(text: t, kind: .comment))
                case .chords(let l) where l.isBlank: out.append(Row(text: "", kind: .blank))
                case .chords(let l):
                    let texts = ChordSheetFormatter.formatLine(line)
                    for (r, t) in texts.enumerated() {
                        out.append(Row(text: t, kind: l.hasChords && r == 0 ? .chords : .lyric))
                    }
                }
            }
        }
        return out
    }

    /// Fonte monoespaçada de 6,5 a 11 pt, a maior em que a linha mais longa cabe na largura útil.
    public static func fontSize(for rows: [Row]) -> Double {
        let longest = rows.filter { [.chords, .lyric, .tab, .comment].contains($0.kind) }.map(\.text.count).max() ?? 0
        guard longest > 0 else { return 11 }
        let fit = (pageWidth - 2 * margin) / (Double(longest) * 0.6)
        return min(max(fit, 6.5), 11)
    }
}
