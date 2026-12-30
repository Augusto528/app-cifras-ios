import Foundation

extension SetlistData {
    /// Itens que apontam para músicas/partituras que existem; separadores sempre valem.
    func isLive(_ item: SetlistItem, songs: Set<String>, scores: Set<String>) -> Bool {
        switch item.kind {
        case .song(let id): songs.contains(id)
        case .score(let id): scores.contains(id)
        case .separator: true
        }
    }

    /// Resumo para a lista de repertórios (contagem e duração total das músicas com duração).
    public func summary(in library: LibraryData) -> Setlist {
        let songs = Dictionary(library.songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let scores = Set(library.scores.map(\.id))
        var s = Setlist(id: id, name: name, songCount: 0, updatedAt: updatedAt, eventDate: eventDate)
        for item in items {
            switch item.kind {
            case .song(let sid):
                guard let song = songs[sid] else { continue }
                s.songCount += 1
                if let d = song.durationSeconds { s.totalSeconds += d } else { s.untimed += 1 }
            case .score(let pid):
                if scores.contains(pid) { s.songCount += 1; s.untimed += 1 }
            case .separator: break
            }
        }
        return s
    }

    /// Itens para a tela de detalhe, na ordem; `entryId` é a posição no repertório.
    public func entries(in library: LibraryData) -> [SetlistEntry] {
        let songs = Dictionary(library.songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let scores = Dictionary(library.scores.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return items.enumerated().compactMap { i, item in
            var e: SetlistEntry
            switch item.kind {
            case .song(let sid):
                guard let song = songs[sid] else { return nil }
                e = SetlistEntry(entryId: Int64(i), position: i, songId: sid, title: song.title, artist: song.artist, originalKey: song.originalKey)
                e.songTransposeSteps = song.transposeSteps
            case .score(let pid):
                guard let score = scores[pid] else { return nil }
                e = SetlistEntry(entryId: Int64(i), position: i, songId: nil, title: score.title, artist: score.artist)
                e.scoreId = pid
            case .separator(let title):
                e = SetlistEntry(entryId: Int64(i), position: i, songId: nil, title: title)
                e.separator = title
            }
            e.transposeSteps = item.transposeSteps
            e.playCapo = item.playCapo
            e.note = item.note
            e.color = item.color
            e.collapsed = Set(item.collapsed)
            return e
        }
    }
}

extension LibraryData {
    public func setlist(_ id: String) -> SetlistData? { setlists.first { $0.id == id } }

    public mutating func updateSetlist(_ id: String, now: Int64, _ change: (inout SetlistData) -> Void) {
        guard let i = setlists.firstIndex(where: { $0.id == id }) else { return }
        change(&setlists[i])
        setlists[i].updatedAt = now
    }

    /// Adiciona músicas (ou partituras, com o prefixo `score:`) ao fim. Com `onlyMissing`, pula as que já estão.
    public mutating func addToSetlist(_ id: String, songIds: [String], onlyMissing: Bool = false, now: Int64) {
        updateSetlist(id, now: now) { s in
            let present = Set(s.items.compactMap { QueueId.entry(of: $0.kind) })
            for entry in songIds where !(onlyMissing && present.contains(entry)) { s.items.append(SetlistItem(QueueId.kind(entry))) }
        }
    }

    /// Quais das entradas já estão no repertório (para o aviso "Já está no repertório").
    public func alreadyInSetlist(_ id: String, songIds: [String]) -> [String] {
        let present = Set((setlist(id)?.items ?? []).compactMap { QueueId.entry(of: $0.kind) })
        return songIds.filter(present.contains)
    }

    /// Cópia com " (cópia)" no nome e os mesmos itens.
    public mutating func duplicateSetlist(_ id: String, newId: String = UUID().uuidString, now: Int64) {
        guard var copy = setlist(id) else { return }
        copy.id = newId
        copy.name += " (cópia)"
        copy.createdAt = now; copy.updatedAt = now
        copy.rehearsals = []
        setlists.append(copy)
    }

    /// Repertório para compartilhar (mesmo formato do backup): só ele, as cifras e partituras dele,
    /// sem pastas e sem separadores da tela inicial; cada cifra vai como versão principal.
    public func shareable(setlist id: String) -> LibraryData? {
        guard let setlist = setlist(id) else { return nil }
        let songIds = Set(setlist.items.compactMap { if case .song(let x) = $0.kind { x } else { nil } })
        // As que são itens e as ligadas às cifras dele: sem o PDF, o botão "Partitura" não apareceria lá.
        let scoreIds = Set(setlist.items.compactMap { if case .score(let x) = $0.kind { x } else { nil } })
            .union(songs.filter { songIds.contains($0.id) }.compactMap(\.scoreId))
        var out = LibraryData()
        out.songs = songs.filter { songIds.contains($0.id) }.map { s in
            var c = s
            c.versionGroup = nil; c.versionName = nil; c.groupId = nil; c.folderIds = []
            return c
        }
        out.scores = scores.filter { scoreIds.contains($0.id) }.map { s in var c = s; c.folderIds = []; c.groupId = nil; return c }
        out.setlists = [setlist]
        return out
    }

    /// Itens do repertório que viram a fila do leitor: músicas e partituras (`score:<id>`), na ordem,
    /// com o índice do item.
    public func playQueue(setlist id: String) -> (songIds: [String], itemIndexes: [Int]) {
        var ids: [String] = [], idx: [Int] = []
        let liveSongs = Set(songs.map(\.id)), liveScores = Set(scores.map(\.id))
        for (i, item) in (setlist(id)?.items ?? []).enumerated() {
            switch item.kind {
            case .song(let sid) where liveSongs.contains(sid): ids.append(sid); idx.append(i)
            case .score(let pid) where liveScores.contains(pid): ids.append(QueueId.score(pid)); idx.append(i)
            default: break
            }
        }
        return (ids, idx)
    }
}

/// Entradas da fila do leitor: o id de uma música, ou `score:<id>` para uma partitura.
public enum QueueId {
    public static func score(_ id: String) -> String { "score:" + id }

    public static func scoreId(_ entry: String) -> String? {
        entry.hasPrefix("score:") ? String(entry.dropFirst(6)) : nil
    }

    static func entry(of kind: SetlistItem.Kind) -> String? {
        switch kind {
        case .song(let id): id
        case .score(let id): score(id)
        case .separator: nil
        }
    }

    static func kind(_ entry: String) -> SetlistItem.Kind {
        scoreId(entry).map(SetlistItem.Kind.score) ?? .song(entry)
    }
}
