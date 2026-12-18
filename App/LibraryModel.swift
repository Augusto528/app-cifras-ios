import CifrasCore
import Foundation
import Observation

/// A biblioteca do app: lê e grava `library.json` na pasta Documentos (visível no app Arquivos).
@Observable @MainActor
final class LibraryModel {
    private(set) var data = LibraryData()
    /// Se a biblioteca salva não abriu, nada é gravado por cima dela.
    private(set) var loadError: String?
    let files: LibraryFiles

    init() {
        files = LibraryFiles(root: URL.documentsDirectory)
        do { data = try files.load() } catch { loadError = "Não foi possível abrir a biblioteca: \(error)" }
    }

    static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    private func commit(_ new: LibraryData) throws {
        if let loadError { throw LibraryError(message: loadError) }
        try files.save(new)
        data = new
    }

    /// Cria ou atualiza uma música.
    func save(_ song: Song) throws {
        var s = song
        let now = Self.nowMs
        if s.createdAt == 0 { s.createdAt = now }
        s.updatedAt = now
        var new = data
        if let i = new.songs.firstIndex(where: { $0.id == s.id }) { new.songs[i] = s } else { new.songs.append(s) }
        try commit(new)
    }

    /// Apaga músicas e os itens de repertório que apontavam para elas.
    func delete(songIds: Set<String>) throws {
        var new = data
        new.songs.removeAll { songIds.contains($0.id) }
        for i in new.setlists.indices {
            new.setlists[i].items.removeAll { if case .song(let id) = $0.kind { songIds.contains(id) } else { false } }
        }
        try commit(new)
    }

    /// Cria o .zip e devolve o arquivo (também guardado em Documentos/backups, os 5 últimos).
    func makeBackup() throws -> URL {
        try files.makeBackup(data, appVersion: Self.appVersion)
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
