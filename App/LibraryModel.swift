import CifrasCore
import Foundation
import Observation

/// A biblioteca do app: lê e grava `library.json` na pasta Documentos (visível no app Arquivos).
@Observable @MainActor
final class LibraryModel {
    private(set) var data = LibraryData() { didSet { cachedSummaries = nil } }
    @ObservationIgnored private var cachedSummaries: [SongSummary]?
    @ObservationIgnored private var summaryOf: [String: (song: Song, summary: SongSummary)] = [:]
    /// Resumos para listas e pesquisa. Quando a biblioteca muda, só as músicas alteradas são refeitas:
    /// o resumo normaliza a letra inteira, e abrir uma música já muda a biblioteca.
    var summaries: [SongSummary] {
        let songs = data.songs
        if let cachedSummaries { return cachedSummaries }
        var kept: [String: (song: Song, summary: SongSummary)] = [:]
        let new = songs.map { s in
            let summary = summaryOf[s.id].flatMap { $0.song == s ? $0.summary : nil } ?? s.summary
            kept[s.id] = (s, summary)
            return summary
        }
        summaryOf = kept
        cachedSummaries = new
        return new
    }
    /// Se a biblioteca salva não abriu, nada é gravado por cima dela.
    private(set) var loadError: String?
    let files: LibraryFiles
    /// Aba de categoria escolhida; a mesma em Cifras e Partituras (nula = Todas).
    var category: String?
    /// Edições anteriores das cifras (20 por música); fica só neste aparelho, fora do backup, como no Android.
    private(set) var history: [SongHistoryEntry] = []
    private var historyURL: URL { files.root.appendingPathComponent("history.json") }

    init() {
        files = LibraryFiles(root: URL.documentsDirectory)
        do { data = try files.load() } catch { loadError = "Não foi possível abrir a biblioteca: \(error)" }
        history = (try? JSONDecoder().decode([SongHistoryEntry].self, from: Data(contentsOf: historyURL))) ?? []
    }

    /// Guarda o arquivo com erro ao lado e volta ao último backup local que abrir.
    func recover() throws {
        data = try files.recover()
        loadError = nil
    }

    static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    private func commit(_ new: LibraryData) throws {
        if let loadError { throw LibraryError(message: loadError) }
        try files.save(new)
        data = new
    }

    /// Aplica uma mudança e grava. Se a gravação falhar, nada muda na tela.
    func update(_ change: (inout LibraryData) -> Void) throws {
        var new = data
        change(&new)
        try commit(new)
    }

    /// Cria ou atualiza uma música.
    func save(_ song: Song) throws {
        var s = song
        let now = Self.nowMs
        if s.createdAt == 0 { s.createdAt = now }
        s.updatedAt = now
        if let old = self.song(s.id) {
            let log = SongHistoryLog.record(old, replacedBy: s, in: history, now: now)
            if log != history {
                history = log
                try? JSONEncoder().encode(log).write(to: historyURL, options: .atomic)
            }
        }
        try update { d in
            if let i = d.songs.firstIndex(where: { $0.id == s.id }) { d.songs[i] = s } else { d.songs.append(s) }
        }
    }

    /// Muda só preferências de leitura da música (tom, capo, velocidade, favorito): não conta como edição.
    func adjust(_ songId: String, _ change: (inout Song) -> Void) {
        try? update { d in
            if let i = d.songs.firstIndex(where: { $0.id == songId }) { change(&d.songs[i]) }
        }
    }

    func song(_ id: String) -> Song? { data.songs.first { $0.id == id } }

    /// Cria o .zip e devolve o arquivo (também guardado em Documentos/backups, os 5 últimos).
    func makeBackup() throws -> URL {
        // Sem a biblioteca aberta, o backup sairia vazio e empurraria os bons para fora dos 5.
        if let loadError { throw LibraryError(message: loadError) }
        return try files.makeBackup(data, appVersion: Self.appVersion)
    }

    /// .zip só com o repertório, as cifras e as partituras dele, para mandar a outro aparelho.
    func shareSetlist(_ id: String) throws -> URL {
        guard let shared = data.shareable(setlist: id) else { throw LibraryError(message: "Repertório não encontrado.") }
        let safe = (shared.setlists.first?.name ?? "repertorio").replacingOccurrences(of: "/", with: "-")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("Repertório \(safe).zip")
        var out = shared
        out.exportedAt = Self.nowMs
        out.appVersion = Self.appVersion
        try files.writeArchive(out, to: url)
        return url
    }

    func openBackup(_ url: URL) throws -> LibraryFiles.OpenedBackup {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try files.openBackup(url)
    }

    func restore(_ backup: LibraryFiles.OpenedBackup, strategy: ConflictStrategy) throws -> BackupPlanner.Merge {
        if let loadError { throw LibraryError(message: loadError) }
        let merge = try files.restore(backup, into: data, strategy: strategy)
        data = merge.library
        return merge
    }
}

struct LibraryError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}
