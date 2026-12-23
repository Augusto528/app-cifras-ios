public enum LibrarySort: Sendable, CaseIterable { case title, artist, recent, mostPlayed }

public struct LibraryFilters: Sendable, Equatable {
    public var query = ""
    public var favoritesOnly = false
    public var artist: String?
    public var sort = LibrarySort.title
    /// Só músicas neste tom (como salvo na música).
    public var key: String?
    /// Só músicas que usam este acorde.
    public var chord: String?
    /// Só as que nunca foram tocadas.
    public var neverPlayed = false

    public init() {}

    public var isActive: Bool { query.isNotBlank || favoritesOnly || artist != nil || key != nil || chord != nil || neverPlayed }
}

public enum LibrarySearch {
    /// Músicas da tela. No início (`members` nulo) aparecem todas (só versões principais); dentro de
    /// uma pasta, só as dela. Com algo digitado na pesquisa, procura na biblioteca inteira.
    public static func inFolder(_ songs: [SongSummary], members: Set<String>?, _ f: LibraryFilters) -> [SongSummary] {
        if f.query.isNotBlank { return songs }
        guard let members else { return mainVersions(songs) }
        return songs.filter { members.contains($0.id) }
    }

    /// Só as versões principais (uma versão cuja principal sumiu também conta como principal).
    public static func mainVersions(_ songs: [SongSummary]) -> [SongSummary] {
        let ids = Set(songs.map(\.id))
        return songs.filter { $0.versionGroup == nil || !ids.contains($0.versionGroup!) }
    }

    /// Quantas versões tem cada grupo com mais de uma (chave = id da principal).
    public static func versionCounts(_ songs: [SongSummary]) -> [String: Int] {
        Dictionary(grouping: songs, by: \.versionRoot).mapValues(\.count).filter { $0.value > 1 }
    }

    /// As mais tocadas, da mais para a menos.
    public static func mostPlayed(_ songs: [SongSummary], limit: Int = 10) -> [SongSummary] {
        Array(mainVersions(songs).filter { $0.playCount > 0 }
            .sorted { ($0.playCount, $0.lastPlayedAt ?? 0) > ($1.playCount, $1.lastPlayedAt ?? 0) }
            .prefix(limit))
    }

    /// Últimas músicas abertas, da mais recente para a mais antiga.
    public static func recent(_ songs: [SongSummary], limit: Int = 10) -> [SongSummary] {
        Array(songs.filter { $0.lastOpenedAt != nil }.sorted { $0.lastOpenedAt! > $1.lastOpenedAt! }.prefix(limit))
    }

    /// Repertórios com músicas marcados de `today` até `today + days`, o mais próximo primeiro.
    public static func upcomingEvents(_ setlists: [Setlist], today: Int64, days: Int64 = 3) -> [Setlist] {
        setlists.filter { s in s.songCount > 0 && s.eventDate.map { (today...today + days).contains($0) } == true }
            .sorted { $0.eventDate! < $1.eventDate! }
    }

    /// Pesquisa: cada palavra digitada precisa aparecer no título, no artista ou na letra.
    /// Resultados com a busca no título vêm primeiro.
    public static func filter(_ songs: [SongSummary], _ f: LibraryFilters) -> [SongSummary] {
        let words = TextNormalizer.normalize(f.query).splitKeepingEmpty(" ").filter { !$0.isEmpty }
        let artistKey = f.artist.map(TextNormalizer.normalize)
        let keyFilter = f.key.map(normalizeKey)
        let filtered = songs.filter { song in
            (keyFilter == nil || song.originalKey.map(normalizeKey) == keyFilter)
                && (f.chord == nil || song.chords.contains(f.chord!))
                && (!f.favoritesOnly || song.isFavorite)
                && (!f.neverPlayed || song.playCount == 0)
                && (artistKey == nil || TextNormalizer.normalize(song.artist) == artistKey)
                && words.allSatisfy { w in song.searchText.contains(w) || TextNormalizer.normalize(song.title).contains(w) }
        }
        let sorted = sort(filtered, f.sort, title: \.title, artist: \.artist, updated: \.updatedAt, plays: \.playCount)
        if words.isEmpty { return sorted }
        let q = TextNormalizer.normalize(f.query)
        // Ordenação estável: título que contém a busca primeiro, o resto na ordem escolhida.
        return sorted.filter { TextNormalizer.normalize($0.title).contains(q) }
            + sorted.filter { !TextNormalizer.normalize($0.title).contains(q) }
    }

    /// Filtros das partituras, iguais aos das cifras: favoritas, nunca tocadas, artista e ordem.
    public static func filterScores(_ scores: [Score], _ f: LibraryFilters) -> [Score] {
        let artistKey = f.artist.map(TextNormalizer.normalize)
        let filtered = scores.filter { s in
            (!f.favoritesOnly || s.isFavorite) && (!f.neverPlayed || s.playCount == 0)
                && (artistKey == nil || TextNormalizer.normalize(s.artist) == artistKey)
        }
        return sort(filtered, f.sort, title: \.title, artist: \.artist, updated: \.updatedAt, plays: \.playCount)
    }

    static func sort<T>(_ items: [T], _ order: LibrarySort, title: KeyPath<T, String>, artist: KeyPath<T, String>,
                        updated: KeyPath<T, Int64>, plays: KeyPath<T, Int>) -> [T] {
        let t = { (x: T) in TextNormalizer.normalize(x[keyPath: title]) }
        switch order {
        case .title:
            return items.map { ($0, t($0)) }.sorted { $0.1 < $1.1 }.map(\.0)
        case .artist:
            // Sem artista vai para o fim.
            let a = { (x: T) -> String in let n = TextNormalizer.normalize(x[keyPath: artist]); return n.isEmpty ? "\u{FFFF}" : n }
            return items.sorted { (a($0), t($0)) < (a($1), t($1)) }
        case .recent:
            return items.sorted { $0[keyPath: updated] > $1[keyPath: updated] }
        case .mostPlayed:
            return items.sorted { $0[keyPath: plays] != $1[keyPath: plays] ? $0[keyPath: plays] > $1[keyPath: plays] : t($0) < t($1) }
        }
    }

    /// Artistas distintos, em ordem alfabética, para o filtro.
    public static func artists(of names: [String]) -> [String] {
        var seen = Set<String>()
        return names.map(\.trimmed).filter { !$0.isEmpty && seen.insert(TextNormalizer.normalize($0)).inserted }
            .sorted { TextNormalizer.normalize($0) < TextNormalizer.normalize($1) }
    }

    /// Tom escrito de um jeito só ("am" e "Am" são o mesmo).
    public static func normalizeKey(_ key: String) -> String { key.trimmed.firstUppercased }

    /// Tons usados na biblioteca, maiores antes de menores, para o filtro.
    public static func keys(of songs: [SongSummary]) -> [String] {
        var seen = Set<String>()
        return songs.compactMap { $0.originalKey.flatMap { $0.isBlank ? nil : normalizeKey($0) } }
            .filter { seen.insert($0).inserted }
            .sorted { ($0.hasSuffix("m") ? 1 : 0, $0) < ($1.hasSuffix("m") ? 1 : 0, $1) }
    }

    /// Acordes usados na biblioteca, os mais comuns primeiro.
    public static func chords(of songs: [SongSummary]) -> [String] {
        var counts: [String: Int] = [:]
        for s in songs { for c in s.chords { counts[c, default: 0] += 1 } }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    /// Aba "Sem categoria" (as outras abas usam o id da categoria).
    public static let noGroup = "sem-categoria"

    /// Itens da categoria `tab` (`noGroup` = os sem categoria); aba nula ou sem itens mostra todos.
    public static func inGroup<T>(_ items: [T], tab: String?, groups: [LibraryGroup], groupOf: (T) -> String?) -> [T] {
        guard let tab else { return items }
        return grouped(items, groups: groups, groupOf: groupOf).first { ($0.0?.id ?? noGroup) == tab }?.1 ?? items
    }

    /// Divide itens (cifras ou partituras) pelas categorias, na ordem delas. Categoria sem itens não
    /// aparece; itens sem categoria (ou de uma que não existe mais) vão no fim, com grupo nulo.
    public static func grouped<T>(_ items: [T], groups: [LibraryGroup], groupOf: (T) -> String?) -> [(LibraryGroup?, [T])] {
        if groups.isEmpty { return [(nil, items)] }
        let ids = Set(groups.map(\.id))
        var byGroup: [String: [T]] = [:]
        var rest: [T] = []
        for item in items {
            if let g = groupOf(item), ids.contains(g) { byGroup[g, default: []].append(item) } else { rest.append(item) }
        }
        var out: [(LibraryGroup?, [T])] = groups.sorted { $0.position < $1.position }.compactMap { g in byGroup[g.id].map { (g, $0) } }
        if !rest.isEmpty { out.append((nil, rest)) }
        return out
    }

    public static func recentScores(_ scores: [Score], limit: Int = 10) -> [Score] {
        Array(scores.filter { $0.lastOpenedAt != nil }.sorted { $0.lastOpenedAt! > $1.lastOpenedAt! }.prefix(limit))
    }

    public static func mostPlayedScores(_ scores: [Score], limit: Int = 10) -> [Score] {
        Array(scores.filter { $0.playCount > 0 }
            .sorted { ($0.playCount, $0.lastPlayedAt ?? 0) > ($1.playCount, $1.lastPlayedAt ?? 0) }
            .prefix(limit))
    }
}
