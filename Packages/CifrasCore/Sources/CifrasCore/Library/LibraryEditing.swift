import Foundation

extension Song {
    /// Dados para listas e pesquisa.
    public var summary: SongSummary {
        var s = SongSummary(id: id, title: title, artist: artist, originalKey: originalKey)
        s.isFavorite = isFavorite
        s.updatedAt = updatedAt
        s.searchText = SearchIndex.build(title: title, artist: artist, content: content)
        s.lastOpenedAt = lastOpenedAt
        s.playCount = playCount
        s.lastPlayedAt = lastPlayedAt
        s.versionGroup = versionGroup
        s.versionName = versionName
        s.listenUrl = listenUrl
        s.bpm = bpm
        s.chords = Set(SongChords.of(content))
        s.groupId = groupId
        return s
    }

    /// Abrir conta uma vez tocada; abrir de novo em menos de 30 minutos não conta.
    public mutating func markPlayed(at now: Int64) {
        if lastPlayedAt.map({ $0 < now - 1_800_000 }) ?? true { playCount += 1 }
        lastPlayedAt = now
        lastOpenedAt = now
    }
}

/// Mudanças na biblioteca, iguais às do Android (o banco lá faz as cascatas).
extension LibraryData {
    public mutating func deleteSongs(_ ids: Set<String>) {
        songs.removeAll { ids.contains($0.id) }
        // Versões de uma principal apagada viram principais.
        for i in songs.indices where songs[i].versionGroup.map(ids.contains) == true { songs[i].versionGroup = nil }
        for i in setlists.indices {
            setlists[i].items.removeAll { if case .song(let id) = $0.kind { ids.contains(id) } else { false } }
        }
    }

    /// Apaga a pasta e as subpastas. As cifras continuam na biblioteca.
    public mutating func deleteFolder(_ id: String) {
        let gone = Set(FolderTree(folders).descendants(id))
        folders.removeAll { gone.contains($0.id) }
        for i in songs.indices { songs[i].folderIds.removeAll(where: gone.contains) }
        for i in scores.indices { scores[i].folderIds.removeAll(where: gone.contains) }
    }

    public mutating func addSongs(_ ids: Set<String>, toFolder folderId: String) {
        for i in songs.indices where ids.contains(songs[i].id) && !songs[i].folderIds.contains(folderId) {
            songs[i].folderIds.append(folderId)
        }
    }

    public mutating func removeSongs(_ ids: Set<String>, fromFolder folderId: String) {
        for i in songs.indices where ids.contains(songs[i].id) { songs[i].folderIds.removeAll { $0 == folderId } }
    }

    /// Põe as músicas num separador da tela inicial (nulo tira do separador).
    public mutating func setGroup(_ ids: Set<String>, groupId: String?) {
        for i in songs.indices where ids.contains(songs[i].id) { songs[i].groupId = groupId }
    }

    /// Apaga o separador; as músicas dele voltam para a lista sem separador.
    public mutating func deleteGroup(_ id: String) {
        groups.removeAll { $0.id == id }
        for i in songs.indices where songs[i].groupId == id { songs[i].groupId = nil }
        for i in scores.indices where scores[i].groupId == id { scores[i].groupId = nil }
    }

    /// Ids das cifras em cada pasta, para as consultas de pasta.
    public var folderLinks: FolderLinks {
        var links = FolderLinks()
        for s in songs { for f in s.folderIds { links.songs[f, default: []].insert(s.id) } }
        for s in scores { for f in s.folderIds { links.scores[f, default: []].insert(s.id) } }
        return links
    }
}
