import Foundation

/// Uma música da biblioteca.
public struct Song: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var artist: String
    public var originalKey: String?
    public var tuning: String?
    /// Capo em que a cifra foi escrita.
    public var capo: Int
    public var content: SongContent
    public var createdAt: Int64
    public var updatedAt: Int64
    public var isFavorite: Bool
    /// Transposição escolhida, em semitons, aplicada na exibição.
    public var transposeSteps: Int = 0
    /// Velocidade de rolagem desta música; nulo usa o padrão.
    public var scrollSpeed: Double?
    public var notes: String = ""
    public var bpm: Int?
    /// Com a duração, a rolagem automática calcula a própria velocidade.
    public var durationSeconds: Int?
    /// Capo em que você vai tocar; nulo segue o `capo` em que a cifra foi escrita.
    public var playCapo: Int?
    public var lastOpenedAt: Int64?
    public var listenUrl: String?
    public var playCount: Int = 0
    public var lastPlayedAt: Int64?
    /// Id da versão principal quando esta é outra versão; nulo na principal.
    public var versionGroup: String?
    public var versionName: String?
    /// Partitura ligada a esta cifra.
    public var scoreId: String?
    /// Separador da tela inicial.
    public var groupId: String?
    /// Pastas onde a música está (pode estar em várias e continua na biblioteca).
    public var folderIds: [String] = []
    /// MP3 de ensaio copiado para dentro do app (nome do arquivo em `audio/`); só neste aparelho.
    public var audioFile: String?
    /// Anotações à mão; a chave é o número de colunas e a unidade é o tamanho da fonte.
    public var ink = SongInk()

    public init(id: String = UUID().uuidString, title: String, artist: String = "", originalKey: String? = nil,
                tuning: String? = nil, capo: Int = 0, content: SongContent = .empty,
                createdAt: Int64 = 0, updatedAt: Int64 = 0, isFavorite: Bool = false) {
        self.id = id; self.title = title; self.artist = artist; self.originalKey = originalKey
        self.tuning = tuning; self.capo = capo; self.content = content
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.isFavorite = isFavorite
    }

    public var versionRoot: String { versionGroup ?? id }
    public var effectivePlayCapo: Int { playCapo ?? capo }
}

/// Dados leves para listas, sem o conteúdo da cifra.
public struct SongSummary: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var artist: String
    public var originalKey: String?
    public var isFavorite: Bool = false
    public var updatedAt: Int64 = 0
    /// Título, artista e letra normalizados para pesquisa.
    public var searchText: String = ""
    public var lastOpenedAt: Int64?
    public var playCount: Int = 0
    public var lastPlayedAt: Int64?
    public var versionGroup: String?
    public var versionName: String?
    public var listenUrl: String?
    public var bpm: Int?
    /// Acordes que a música usa (como escritos, sem repetir).
    public var chords: Set<String> = []
    public var groupId: String?

    public init(id: String, title: String, artist: String = "", originalKey: String? = nil) {
        self.id = id; self.title = title; self.artist = artist; self.originalKey = originalKey
    }

    public var versionRoot: String { versionGroup ?? id }
    public var isMainVersion: Bool { versionGroup == nil }
}

/// Categoria da biblioteca ("Louvor", "Natal"), mostrada em abas. `collapsed` só existe pelo formato do backup.
public struct LibraryGroup: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var position: Int
    public var collapsed: Bool

    public init(id: String, name: String, position: Int = 0, collapsed: Bool = false) {
        self.id = id; self.name = name; self.position = position; self.collapsed = collapsed
    }
}

/// Repertório (culto, show, ensaio).
public struct Setlist: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var songCount: Int
    public var updatedAt: Int64
    /// Dia do evento (dias desde 1970-01-01); nulo = sem data.
    public var eventDate: Int64?
    /// Soma das durações salvas nas músicas, em segundos.
    public var totalSeconds: Int = 0
    /// Itens sem duração salva.
    public var untimed: Int = 0

    public init(id: String, name: String, songCount: Int = 0, updatedAt: Int64 = 0, eventDate: Int64? = nil) {
        self.id = id; self.name = name; self.songCount = songCount; self.updatedAt = updatedAt; self.eventDate = eventDate
    }
}

/// Um item de repertório: cifra, partitura ou separador.
public struct SetlistEntry: Sendable, Equatable, Identifiable {
    public var entryId: Int64
    public var position: Int
    public var songId: String?
    public var title: String
    public var artist: String
    public var originalKey: String?
    public var scoreId: String?
    /// Tom só neste repertório; nulo = o da música.
    public var transposeSteps: Int?
    /// Capo só neste repertório; nulo = o da música.
    public var playCapo: Int?
    /// Título do separador; presente quando o item é um separador.
    public var separator: String?
    public var note: String?
    /// Cor do separador (ARGB).
    public var color: Int64?
    /// Partes da música recolhidas neste repertório.
    public var collapsed: Set<Int> = []
    /// Tom salvo na própria música, usado quando o repertório não muda o tom.
    public var songTransposeSteps: Int = 0

    public init(entryId: Int64, position: Int, songId: String?, title: String, artist: String = "", originalKey: String? = nil) {
        self.entryId = entryId; self.position = position; self.songId = songId
        self.title = title; self.artist = artist; self.originalKey = originalKey
    }

    public var id: Int64 { entryId }
    public var playedSteps: Int { transposeSteps ?? songTransposeSteps }
    public var isSeparator: Bool { songId == nil && scoreId == nil && separator != nil }
    public var hasOverride: Bool { transposeSteps != nil || playCapo != nil }
    public var isScore: Bool { scoreId != nil }
    public var itemId: String { songId ?? scoreId ?? "" }
}

/// Partitura em PDF guardada no app.
public struct Score: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var artist: String
    public var fileName: String
    public var pageCount: Int
    public var createdAt: Int64
    public var updatedAt: Int64
    public var lastOpenedAt: Int64?
    public var lastPage: Int?
    public var cropMargins: Bool = false
    public var playCount: Int = 0
    public var lastPlayedAt: Int64?
    public var isFavorite: Bool = false
    public var groupId: String?
    public var folderIds: [String] = []
    public var ink = SongInk()

    public init(id: String, title: String, artist: String = "", fileName: String = "", pageCount: Int = 1,
                createdAt: Int64 = 0, updatedAt: Int64 = 0) {
        self.id = id; self.title = title; self.artist = artist; self.fileName = fileName
        self.pageCount = pageCount; self.createdAt = createdAt; self.updatedAt = updatedAt
    }
}

/// Pasta da biblioteca; `parentId` nulo = pasta da raiz.
public struct Folder: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var parentId: String?
    public var createdAt: Int64
    /// Cor (ARGB); nula = cor padrão.
    public var color: Int64?
    /// Ordem escolhida à mão; iguais ficam em ordem alfabética.
    public var position: Int

    public init(id: String, name: String, parentId: String? = nil, createdAt: Int64 = 0, color: Int64? = nil, position: Int = 0) {
        self.id = id; self.name = name; self.parentId = parentId; self.createdAt = createdAt
        self.color = color; self.position = position
    }
}

/// Consultas sobre a árvore de pastas, sem acesso ao banco.
public struct FolderTree: Sendable {
    public let folders: [Folder]
    private let byId: [String: Folder]
    private let byParent: [String?: [Folder]]

    public init(_ folders: [Folder]) {
        self.folders = folders
        byId = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        byParent = Dictionary(grouping: folders, by: \.parentId)
    }

    public subscript(id: String?) -> Folder? { id.flatMap { byId[$0] } }

    /// Subpastas diretas, na ordem escolhida (e depois alfabética).
    public func children(_ parentId: String?) -> [Folder] {
        (byParent[parentId] ?? []).sorted { ($0.position, $0.name.lowercased()) < ($1.position, $1.name.lowercased()) }
    }

    /// Caminho da raiz até a pasta (inclusive). Pasta que não existe dá caminho vazio.
    public func path(_ id: String?) -> [Folder] {
        var out: [Folder] = []
        var seen = Set<String>()
        var current = self[id]
        while let c = current, seen.insert(c.id).inserted {
            out.append(c)
            current = self[c.parentId]
        }
        return out.reversed()
    }

    /// A pasta e todas as que estão dentro dela, em qualquer nível.
    public func descendants(_ id: String) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        var queue = [id]
        while !queue.isEmpty {
            let next = queue.removeFirst()
            if seen.insert(next).inserted {
                out.append(next)
                queue += (byParent[next] ?? []).map(\.id)
            }
        }
        return out
    }

    /// Todas as pastas em ordem de leitura: cada pasta seguida das suas subpastas.
    public func flattened() -> [Folder] {
        var out: [Folder] = []
        var seen = Set<String>()
        func visit(_ parentId: String?) {
            for f in children(parentId) where seen.insert(f.id).inserted {
                out.append(f)
                visit(f.id)
            }
        }
        visit(nil)
        return out
    }

    /// Uma pasta não pode ir para dentro dela mesma nem de uma subpasta sua.
    public func canMove(_ folderId: String, to targetParentId: String?) -> Bool {
        guard let target = targetParentId else { return true }
        return !descendants(folderId).contains(target)
    }

    /// Pasta existente, ou nulo (raiz) se ela não existe mais.
    public func existing(_ id: String?) -> String? { self[id]?.id }
}

/// O que está dentro de cada pasta: ids de cifras e de partituras, por id da pasta.
public struct FolderLinks: Sendable, Equatable {
    public var songs: [String: Set<String>]
    public var scores: [String: Set<String>]

    public init(songs: [String: Set<String>] = [:], scores: [String: Set<String>] = [:]) {
        self.songs = songs; self.scores = scores
    }

    public func songsIn(_ folderId: String) -> Set<String> { songs[folderId] ?? [] }
    public func scoresIn(_ folderId: String) -> Set<String> { scores[folderId] ?? [] }

    /// Cifras da pasta e das subpastas dela.
    public func songsUnder(_ tree: FolderTree, _ folderId: String) -> Set<String> {
        tree.descendants(folderId).reduce(into: Set<String>()) { $0.formUnion(songsIn($1)) }
    }

    /// Partituras da pasta e das subpastas dela.
    public func scoresUnder(_ tree: FolderTree, _ folderId: String) -> Set<String> {
        tree.descendants(folderId).reduce(into: Set<String>()) { $0.formUnion(scoresIn($1)) }
    }

    public func foldersOfSong(_ songId: String) -> [String] { songs.filter { $0.value.contains(songId) }.map(\.key) }
    public func foldersOfScore(_ scoreId: String) -> [String] { scores.filter { $0.value.contains(scoreId) }.map(\.key) }
}
