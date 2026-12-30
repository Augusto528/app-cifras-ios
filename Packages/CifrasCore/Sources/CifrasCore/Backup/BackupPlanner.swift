import Foundation

/// O que fazer com músicas do backup que já existem na biblioteca.
public enum ConflictStrategy: Sendable, CaseIterable {
    /// Mantém a música da biblioteca e ignora a do backup.
    case skip
    /// Troca a música da biblioteca pela do backup.
    case replace
    /// Guarda as duas: a do backup entra como uma música nova.
    case keepBoth
}

public struct SongConflict: Sendable, Equatable {
    public var incoming: Song
    public var existing: Song
}

/// Análise do backup antes de restaurar: nada é gravado aqui (porta de `BackupPlanner.kt`).
public struct RestorePlan: Sendable, Equatable {
    public var newSongs: [Song]
    /// Iguais às da biblioteca (mesmo título, artista e cifra): sempre ignoradas.
    public var identical: [SongConflict]
    /// Mesma música (mesmo id, ou mesmo título e artista) com cifra diferente.
    public var conflicts: [SongConflict]
}

public enum BackupPlanner {
    static func sameSongKey(_ s: Song) -> String {
        TextNormalizer.normalize(s.title) + "|" + TextNormalizer.normalize(s.artist)
    }

    static func fingerprint(_ s: Song) -> String {
        let json = (try? JSONEncoder.sorted.encode(s.content)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return sameSongKey(s) + "|" + json
    }

    public static func plan(_ backup: LibraryData, existing: [Song]) -> RestorePlan {
        let byId = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let byKey = Dictionary(grouping: existing, by: sameSongKey)
        var plan = RestorePlan(newSongs: [], identical: [], conflicts: [])
        let incomingIds = Set(backup.songs.map(\.id))
        // Por nome, só vale quem não tem par próprio no arquivo e é do mesmo tipo: a versão "Acústica"
        // tem o título e o artista da principal, mas não é ela.
        func sameName(_ song: Song) -> Song? {
            byKey[sameSongKey(song)]?.first {
                !incomingIds.contains($0.id) && ($0.versionGroup == nil) == (song.versionGroup == nil)
                    && (song.versionGroup == nil || $0.versionName == song.versionName)
            }
        }
        var seen = Set<String>()
        // O mesmo arquivo pode trazer a mesma música duas vezes; vale a primeira.
        for song in backup.songs where seen.insert(song.id).inserted {
            guard let match = byId[song.id] ?? sameName(song) else {
                plan.newSongs.append(song)
                continue
            }
            if fingerprint(match) == fingerprint(song) {
                plan.identical.append(SongConflict(incoming: song, existing: match))
            } else {
                plan.conflicts.append(SongConflict(incoming: song, existing: match))
            }
        }
        return plan
    }

    /// O resultado de juntar o backup à biblioteca, pronto para gravar, e as partituras novas
    /// (os PDFs delas precisam ser copiados).
    public struct Merge: Sendable {
        public var library: LibraryData
        public var newScoreIds: [String]
        /// Id da música no arquivo → id que ela tem na biblioteca (para levar os memos junto).
        public var songIdMap: [String: String] = [:]
        public var addedSongs: Int
        public var replacedSongs: Int
    }

    /// Junta o backup à biblioteca. Repertórios voltam apontando para as músicas certas, mesmo
    /// quando a música foi mantida, substituída ou duplicada.
    public static func merge(_ backup: LibraryData, into library: LibraryData, strategy: ConflictStrategy,
                             newId: () -> String = { UUID().uuidString }) -> Merge {
        let plan = plan(backup, existing: library.songs)
        var out = library
        var songIds: [String: String] = [:]
        var existingIds = Set(library.songs.map(\.id))
        var added = 0, replaced = 0

        func insert(_ song: Song, id: String) {
            var s = song
            s.id = id
            out.songs.append(s)
            existingIds.insert(id)
            songIds[song.id] = id
            added += 1
        }

        for song in plan.newSongs {
            insert(song, id: existingIds.contains(song.id) ? newId() : song.id)
        }
        for c in plan.identical { songIds[c.incoming.id] = c.existing.id }
        for c in plan.conflicts {
            switch strategy {
            case .skip:
                songIds[c.incoming.id] = c.existing.id
            case .replace:
                var s = c.incoming
                s.id = c.existing.id
                // Um repertório recebido vem sem pastas, categoria e versão: o que já estava arrumado aqui fica.
                if s.folderIds.isEmpty { s.folderIds = c.existing.folderIds }
                s.groupId = s.groupId ?? c.existing.groupId
                s.versionGroup = s.versionGroup ?? c.existing.versionGroup
                s.versionName = s.versionName ?? c.existing.versionName
                s.scoreId = s.scoreId ?? c.existing.scoreId
                s.audioFile = c.existing.audioFile
                if let i = out.songs.firstIndex(where: { $0.id == s.id }) { out.songs[i] = s }
                songIds[c.incoming.id] = s.id
                replaced += 1
            case .keepBoth:
                insert(c.incoming, id: newId())
            }
        }

        // Pastas e separadores: entram os que ainda não existem.
        let folderIds = Set(out.folders.map(\.id))
        out.folders += backup.folders.filter { !folderIds.contains($0.id) }
        let allFolders = FolderTree(out.folders)
        let groupIds = Set(out.groups.map(\.id))
        out.groups += backup.groups.filter { !groupIds.contains($0.id) }

        // Partituras: pelo id (a mesma partitura não duplica).
        let scoreIds = Set(out.scores.map(\.id))
        let newScores = backup.scores.filter { !scoreIds.contains($0.id) }
        out.scores += newScores
        let knownScores = Set(out.scores.map(\.id))

        // Músicas que vieram do backup: ajusta versão principal e pastas aos ids finais.
        let incomingIds = Set(songIds.values)
        for i in out.songs.indices where incomingIds.contains(out.songs[i].id) {
            if let g = out.songs[i].versionGroup {
                let root = songIds[g] ?? g
                out.songs[i].versionGroup = root == out.songs[i].id ? nil : root
            }
            out.songs[i].folderIds = out.songs[i].folderIds.filter { allFolders[$0] != nil }
        }

        for setlist in backup.setlists {
            var s = setlist
            s.items = setlist.items.compactMap { item in
                var it = item
                switch item.kind {
                case .song(let id):
                    guard let mapped = songIds[id] else { return nil }
                    it.kind = .song(mapped)
                case .score(let id):
                    guard knownScores.contains(id) else { return nil }
                case .separator: break
                }
                return it
            }
            // Restaurar o mesmo backup de novo não duplica o repertório.
            if let i = out.setlists.firstIndex(where: { $0.id == s.id }) { out.setlists[i] = s } else { out.setlists.append(s) }
        }
        // Ensaios avulsos: o mesmo ensaio não duplica; vale o do arquivo.
        let restored = Set(backup.rehearsals.map(\.id))
        out.rehearsals = out.rehearsals.filter { !restored.contains($0.id) } + backup.rehearsals
        return Merge(library: out, newScoreIds: newScores.map(\.id), songIdMap: songIds, addedSongs: added, replacedSongs: replaced)
    }
}

extension JSONEncoder {
    static var sorted: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }
}
