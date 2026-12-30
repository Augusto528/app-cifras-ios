import Foundation

/// Tudo o que o app guarda (menos os PDFs), no mesmo formato do `backup.json` do Android
/// (Apêndice A do contexto). O app grava isto em `library.json`; o backup é este arquivo dentro
/// de um .zip com os PDFs.
///
/// shortcut: a biblioteca inteira fica na memória e é regravada a cada mudança. Serve para
/// alguns milhares de cifras; com muito mais, trocar por SQLite (GRDB).
public struct LibraryData: Sendable, Equatable, Codable {
    public static let format = "cifras-backup"
    public static let formatVersion = 1

    public var exportedAt: Int64 = 0
    public var appVersion: String?
    public var songs: [Song] = []
    public var setlists: [SetlistData] = []
    public var scores: [Score] = []
    public var folders: [Folder] = []
    public var groups: [LibraryGroup] = []
    /// Ensaios avulsos; os de um repertório ficam em `SetlistData.rehearsals`.
    public var rehearsals: [Rehearsal] = []

    public init(songs: [Song] = [], setlists: [SetlistData] = [], scores: [Score] = [],
                folders: [Folder] = [], groups: [LibraryGroup] = []) {
        self.songs = songs; self.setlists = setlists; self.scores = scores
        self.folders = folders; self.groups = groups
    }

    public enum FormatError: LocalizedError, Equatable {
        case notABackup
        case newerVersion(Int)

        public var errorDescription: String? {
            switch self {
            case .notABackup: "Este arquivo não é um backup nem um repertório da Cifras."
            case .newerVersion: "Este arquivo foi feito por uma versão mais nova da Cifras. Atualize o app para abrir."
            }
        }
    }

    enum CodingKeys: String, CodingKey {
        case format, formatVersion, exportedAt, appVersion, songs, setlists, scores, folders, groups, rehearsals
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decodeIfPresent(String.self, forKey: .format) == Self.format else { throw FormatError.notABackup }
        let version = try c.get(.formatVersion, 1)
        guard version <= Self.formatVersion else { throw FormatError.newerVersion(version) }
        exportedAt = try c.get(.exportedAt, 0)
        appVersion = try c.decodeIfPresent(String.self, forKey: .appVersion)
        songs = try c.get(.songs, [])
        setlists = try c.get(.setlists, [])
        scores = try c.get(.scores, [])
        folders = try c.get(.folders, [])
        groups = try c.get(.groups, [])
        rehearsals = try c.get(.rehearsals, [])
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.format, forKey: .format)
        try c.encode(Self.formatVersion, forKey: .formatVersion)
        try c.encode(exportedAt, forKey: .exportedAt)
        try c.encodeIfPresent(appVersion, forKey: .appVersion)
        try c.encode(songs, forKey: .songs)
        try c.encode(setlists, forKey: .setlists)
        try c.encode(scores, forKey: .scores)
        try c.encode(folders, forKey: .folders)
        try c.encode(groups, forKey: .groups)
        try c.encode(rehearsals, forKey: .rehearsals)
    }

    public static func decode(_ data: Data) throws -> LibraryData {
        try JSONDecoder().decode(LibraryData.self, from: data)
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }
}

// MARK: - Repertórios

/// Um item de repertório como é guardado: cifra, partitura ou separador, com os ajustes só deste repertório.
public struct SetlistItem: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case song(String)
        case score(String)
        case separator(String)
    }

    public var kind: Kind
    public var transposeSteps: Int?
    public var playCapo: Int?
    public var note: String?
    /// Cor do separador (ARGB).
    public var color: Int64?
    /// Seções recolhidas neste repertório (a partir de 0).
    public var collapsed: [Int] = []

    public init(_ kind: Kind, transposeSteps: Int? = nil, playCapo: Int? = nil, note: String? = nil,
                color: Int64? = nil, collapsed: [Int] = []) {
        self.kind = kind; self.transposeSteps = transposeSteps; self.playCapo = playCapo
        self.note = note; self.color = color; self.collapsed = collapsed
    }

    /// Como no backup: `song:<id>`, `score:<id>` ou `sep:<título>`.
    var code: String {
        switch kind {
        case .song(let id): "song:\(id)"
        case .score(let id): "score:\(id)"
        case .separator(let title): "sep:\(title)"
        }
    }

    init?(code: String) {
        guard let colon = code.firstIndex(of: ":") else { return nil }
        let value = String(code[code.index(after: colon)...])
        switch code[..<colon] {
        case "song": kind = .song(value)
        case "score": kind = .score(value)
        case "sep": kind = .separator(value)
        default: return nil
        }
    }

    var hasKeys: Bool { transposeSteps != nil || playCapo != nil || note != nil || color != nil || !collapsed.isEmpty }
}

/// Repertório como é guardado (culto, show, ensaio).
public struct SetlistData: Sendable, Equatable, Identifiable, Codable {
    public var id: String
    public var name: String
    public var createdAt: Int64
    public var updatedAt: Int64
    /// Dia do evento (dias desde 1970-01-01); nulo = sem data.
    public var eventDate: Int64?
    public var items: [SetlistItem]
    /// Ensaios deste repertório (somem com ele).
    public var rehearsals: [Rehearsal] = []

    public init(id: String = UUID().uuidString, name: String, createdAt: Int64 = 0, updatedAt: Int64 = 0,
                eventDate: Int64? = nil, items: [SetlistItem] = []) {
        self.id = id; self.name = name; self.createdAt = createdAt; self.updatedAt = updatedAt
        self.eventDate = eventDate; self.items = items
    }

    enum CodingKeys: String, CodingKey { case id, name, createdAt, updatedAt, eventDate, songIds, items, itemKeys, rehearsals }

    struct ItemKeys: Codable {
        var transposeSteps: Int?
        var playCapo: Int?
        var note: String?
        var color: Int64?
        /// Lista de números, como o Android lê; aceita também o texto ("1,3") que versões antigas deste app gravavam.
        var collapsed: [Int]?

        enum CodingKeys: String, CodingKey { case transposeSteps, playCapo, note, color, collapsed }

        init(_ item: SetlistItem) {
            transposeSteps = item.transposeSteps; playCapo = item.playCapo; note = item.note; color = item.color
            collapsed = item.collapsed.isEmpty ? nil : item.collapsed
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            transposeSteps = try c.decodeIfPresent(Int.self, forKey: .transposeSteps)
            playCapo = try c.decodeIfPresent(Int.self, forKey: .playCapo)
            note = try c.decodeIfPresent(String.self, forKey: .note)
            color = try c.decodeIfPresent(Int64.self, forKey: .color)
            if let list = try? c.decodeIfPresent([Int].self, forKey: .collapsed) {
                collapsed = list
            } else {
                collapsed = SectionFolding.decode(try c.decodeIfPresent(String.self, forKey: .collapsed)).sorted()
            }
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.get(.name, "")
        createdAt = try c.get(.createdAt, 0)
        updatedAt = try c.get(.updatedAt, 0)
        eventDate = try c.decodeIfPresent(Int64.self, forKey: .eventDate)
        rehearsals = try c.get(.rehearsals, [])
        let codes = try c.get(.items, [String]())
        if codes.isEmpty {
            items = try c.get(.songIds, [String]()).map { SetlistItem(.song($0)) }
        } else {
            let keys = try c.get(.itemKeys, [ItemKeys?]())
            items = codes.enumerated().compactMap { i, code in
                guard var item = SetlistItem(code: code) else { return nil }
                if i < keys.count, let k = keys[i] {
                    item.transposeSteps = k.transposeSteps; item.playCapo = k.playCapo; item.note = k.note
                    item.color = k.color; item.collapsed = k.collapsed ?? []
                }
                return item
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(eventDate, forKey: .eventDate)
        try c.encode(items.compactMap { if case .song(let id) = $0.kind { id } else { nil } }, forKey: .songIds)
        try c.encode(items.map(\.code), forKey: .items)
        try c.encode(items.map { $0.hasKeys ? ItemKeys($0) : nil }, forKey: .itemKeys)
        try c.encode(rehearsals, forKey: .rehearsals)
    }
}

// MARK: - Codable dos modelos (campos do backup; os que faltam usam o padrão)

extension KeyedDecodingContainer {
    func get<T: Decodable>(_ key: Key, _ fallback: T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? fallback
    }

    /// `folderIds`, ou `folderId` de backups antigos.
    func folderIds(_ list: Key, legacy: Key) throws -> [String] {
        if let ids = try decodeIfPresent([String].self, forKey: list) { return ids }
        return try decodeIfPresent(String.self, forKey: legacy).map { [$0] } ?? []
    }
}

extension Song: Codable {
    enum CodingKeys: String, CodingKey {
        case id, title, artist, originalKey, tuning, capo, content, createdAt, updatedAt, isFavorite,
             transposeSteps, scrollSpeed, notes, bpm, durationSeconds, playCapo, folderIds, folderId,
             listenUrl, playCount, lastPlayedAt, versionGroup, versionName,
             // Só do iOS (o Android ignora):
             lastOpenedAt, scoreId, groupId, audioFile, ink
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), title: try c.get(.title, ""))
        artist = try c.get(.artist, "")
        originalKey = try c.decodeIfPresent(String.self, forKey: .originalKey)
        tuning = try c.decodeIfPresent(String.self, forKey: .tuning)
        capo = try c.get(.capo, 0)
        content = try c.get(.content, .empty)
        createdAt = try c.get(.createdAt, 0)
        updatedAt = try c.get(.updatedAt, 0)
        isFavorite = try c.get(.isFavorite, false)
        transposeSteps = try c.get(.transposeSteps, 0)
        scrollSpeed = try c.decodeIfPresent(Double.self, forKey: .scrollSpeed)
        notes = try c.get(.notes, "")
        bpm = try c.decodeIfPresent(Int.self, forKey: .bpm)
        durationSeconds = try c.decodeIfPresent(Int.self, forKey: .durationSeconds)
        playCapo = try c.decodeIfPresent(Int.self, forKey: .playCapo)
        folderIds = try c.folderIds(.folderIds, legacy: .folderId)
        listenUrl = try c.decodeIfPresent(String.self, forKey: .listenUrl)
        playCount = try c.get(.playCount, 0)
        lastPlayedAt = try c.decodeIfPresent(Int64.self, forKey: .lastPlayedAt)
        versionGroup = try c.decodeIfPresent(String.self, forKey: .versionGroup)
        versionName = try c.decodeIfPresent(String.self, forKey: .versionName)
        lastOpenedAt = try c.decodeIfPresent(Int64.self, forKey: .lastOpenedAt)
        scoreId = try c.decodeIfPresent(String.self, forKey: .scoreId)
        groupId = try c.decodeIfPresent(String.self, forKey: .groupId)
        audioFile = try c.decodeIfPresent(String.self, forKey: .audioFile)
        ink = try c.decodeIfPresent(SongInk.self, forKey: .ink) ?? SongInk()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(artist, forKey: .artist)
        try c.encodeIfPresent(originalKey, forKey: .originalKey)
        try c.encodeIfPresent(tuning, forKey: .tuning)
        try c.encode(capo, forKey: .capo)
        try c.encode(content, forKey: .content)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(isFavorite, forKey: .isFavorite)
        try c.encode(transposeSteps, forKey: .transposeSteps)
        try c.encodeIfPresent(scrollSpeed, forKey: .scrollSpeed)
        try c.encode(notes, forKey: .notes)
        try c.encodeIfPresent(bpm, forKey: .bpm)
        try c.encodeIfPresent(durationSeconds, forKey: .durationSeconds)
        try c.encodeIfPresent(playCapo, forKey: .playCapo)
        try c.encode(folderIds, forKey: .folderIds)
        try c.encodeIfPresent(listenUrl, forKey: .listenUrl)
        try c.encode(playCount, forKey: .playCount)
        try c.encodeIfPresent(lastPlayedAt, forKey: .lastPlayedAt)
        try c.encodeIfPresent(versionGroup, forKey: .versionGroup)
        try c.encodeIfPresent(versionName, forKey: .versionName)
        try c.encodeIfPresent(lastOpenedAt, forKey: .lastOpenedAt)
        try c.encodeIfPresent(scoreId, forKey: .scoreId)
        try c.encodeIfPresent(groupId, forKey: .groupId)
        try c.encodeIfPresent(audioFile, forKey: .audioFile)
        if !ink.isEmpty { try c.encode(ink, forKey: .ink) }
    }
}

extension Score: Codable {
    enum CodingKeys: String, CodingKey {
        case id, title, artist, pageCount, createdAt, updatedAt, cropMargins, playCount, lastPlayedAt,
             isFavorite, folderIds, folderId,
             fileName, lastOpenedAt, lastPage, groupId, ink
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), title: try c.get(.title, ""))
        artist = try c.get(.artist, "")
        fileName = try c.get(.fileName, "")
        pageCount = try c.get(.pageCount, 1)
        createdAt = try c.get(.createdAt, 0)
        updatedAt = try c.get(.updatedAt, 0)
        cropMargins = try c.get(.cropMargins, false)
        playCount = try c.get(.playCount, 0)
        lastPlayedAt = try c.decodeIfPresent(Int64.self, forKey: .lastPlayedAt)
        isFavorite = try c.get(.isFavorite, false)
        folderIds = try c.folderIds(.folderIds, legacy: .folderId)
        lastOpenedAt = try c.decodeIfPresent(Int64.self, forKey: .lastOpenedAt)
        lastPage = try c.decodeIfPresent(Int.self, forKey: .lastPage)
        groupId = try c.decodeIfPresent(String.self, forKey: .groupId)
        ink = try c.decodeIfPresent(SongInk.self, forKey: .ink) ?? SongInk()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(artist, forKey: .artist)
        try c.encode(pageCount, forKey: .pageCount)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(cropMargins, forKey: .cropMargins)
        try c.encode(playCount, forKey: .playCount)
        try c.encodeIfPresent(lastPlayedAt, forKey: .lastPlayedAt)
        try c.encode(isFavorite, forKey: .isFavorite)
        try c.encode(folderIds, forKey: .folderIds)
        try c.encode(fileName, forKey: .fileName)
        try c.encodeIfPresent(lastOpenedAt, forKey: .lastOpenedAt)
        try c.encodeIfPresent(lastPage, forKey: .lastPage)
        try c.encodeIfPresent(groupId, forKey: .groupId)
        if !ink.isEmpty { try c.encode(ink, forKey: .ink) }
    }
}

extension Folder: Codable {
    enum CodingKeys: String, CodingKey { case id, name, parentId, createdAt, color, position }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), name: try c.get(.name, ""),
                  parentId: try c.decodeIfPresent(String.self, forKey: .parentId),
                  createdAt: try c.get(.createdAt, 0), color: try c.decodeIfPresent(Int64.self, forKey: .color),
                  position: try c.get(.position, 0))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(parentId, forKey: .parentId)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(color, forKey: .color)
        try c.encode(position, forKey: .position)
    }
}

extension LibraryGroup: Codable {
    enum CodingKeys: String, CodingKey { case id, name, position, collapsed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), name: try c.get(.name, ""),
                  position: try c.get(.position, 0), collapsed: try c.get(.collapsed, false))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(position, forKey: .position)
        try c.encode(collapsed, forKey: .collapsed)
    }
}
