import Foundation
import ZIPFoundation

/// Onde o app guarda tudo, dentro de uma pasta (no iPad, a pasta Documentos do app):
/// `library.json`, `scores/<id>.pdf` e `backups/` (cópias locais dos últimos backups).
public struct LibraryFiles: Sendable {
    public let root: URL
    public static let keptBackups = 5

    public init(root: URL) { self.root = root }

    public var libraryURL: URL { root.appendingPathComponent("library.json") }
    public var scoresDir: URL { root.appendingPathComponent("scores", isDirectory: true) }
    public var backupsDir: URL { root.appendingPathComponent("backups", isDirectory: true) }
    public var memosDir: URL { root.appendingPathComponent("memos", isDirectory: true) }
    public var audioDir: URL { root.appendingPathComponent("audio", isDirectory: true) }
    public func memosDir(_ songId: String) -> URL { memosDir.appendingPathComponent(songId, isDirectory: true) }

    /// Gravações de ensaio da música, da mais nova para a mais antiga.
    public func memos(_ songId: String) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: memosDir(songId), includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "m4a" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    public func pdfURL(_ scoreId: String) -> URL { scoresDir.appendingPathComponent("\(scoreId).pdf") }

    /// Biblioteca salva; vazia na primeira vez.
    public func load() throws -> LibraryData {
        guard FileManager.default.fileExists(atPath: libraryURL.path) else { return LibraryData() }
        return try LibraryData.decode(Data(contentsOf: libraryURL))
    }

    /// Grava de uma vez (arquivo temporário e troca), para não deixar a biblioteca pela metade.
    public func save(_ library: LibraryData) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try library.encoded().write(to: libraryURL, options: .atomic)
    }

    /// A biblioteca salva não abre: guarda o arquivo com erro ao lado e volta ao backup local mais novo que
    /// abrir (ou à biblioteca vazia, se não houver nenhum).
    public func recover(now: Date = Date()) throws -> LibraryData {
        let fm = FileManager.default
        let aside = root.appendingPathComponent("library-com-erro-\(Int(now.timeIntervalSince1970)).json")
        try fm.moveItem(at: libraryURL, to: aside)
        let names = ((try? fm.contentsOfDirectory(atPath: backupsDir.path)) ?? []).filter { $0.hasPrefix("backup-") }.sorted(by: >)
        for name in names {
            if let opened = try? openBackup(backupsDir.appendingPathComponent(name)),
               let merge = try? restore(opened, into: LibraryData(), strategy: .skip) { return merge.library }
        }
        return LibraryData()
    }

    // MARK: Backup

    /// Nomes aceitos dentro do .zip (proteção contra caminhos maliciosos, como no Android).
    static let allowedEntry = Rx(#"backup\.json|scores/[A-Za-z0-9_-]+\.pdf|memos/[A-Za-z0-9_-]+/memo-[A-Za-z0-9_-]+\.m4a"#)

    /// Cria o .zip do backup em `backups/backup-AAAA-MM-DD-HHmm.zip` e apaga os mais antigos que os 5 últimos.
    public func makeBackup(_ library: LibraryData, now: Date = Date(), appVersion: String? = nil) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: backupsDir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmm"
        let url = backupsDir.appendingPathComponent("backup-\(f.string(from: now)).zip")
        // Grava ao lado e troca no fim: um backup interrompido não deixa um .zip quebrado entre os 5.
        let partial = backupsDir.appendingPathComponent("parcial.zip")
        try? fm.removeItem(at: partial)

        var data = library
        data.exportedAt = Int64(now.timeIntervalSince1970 * 1000)
        data.appVersion = appVersion
        try writeArchive(data, to: partial)
        try? fm.removeItem(at: url)
        try fm.moveItem(at: partial, to: url)

        let old = try fm.contentsOfDirectory(atPath: backupsDir.path)
            .filter { $0.hasPrefix("backup-") && $0.hasSuffix(".zip") }
            .sorted(by: >)
            .dropFirst(Self.keptBackups)
        for name in old { try? fm.removeItem(at: backupsDir.appendingPathComponent(name)) }
        return url
    }

    /// Grava `backup.json` e os PDFs que existirem num .zip.
    public func writeArchive(_ library: LibraryData, to url: URL) throws {
        let archive = try Archive(url: url, accessMode: .create)
        let json = try library.encoded()
        try archive.addEntry(with: "backup.json", type: .file, uncompressedSize: Int64(json.count),
                             compressionMethod: .deflate) { position, size in
            json.subdata(in: Int(position)..<Int(position) + size)
        }
        for score in library.scores where FileManager.default.fileExists(atPath: pdfURL(score.id).path) {
            try archive.addEntry(with: "scores/\(score.id).pdf", relativeTo: root)
        }
        for song in library.songs {
            for memo in memos(song.id) {
                try archive.addEntry(with: "memos/\(song.id)/\(memo.lastPathComponent)", fileURL: memo)
            }
        }
    }

    /// Backup aberto e pronto para juntar à biblioteca: os PDFs ficam numa pasta temporária.
    public struct OpenedBackup: Sendable {
        public var data: LibraryData
        public var pdfDir: URL
        /// Pasta com `<id da música>/memo-*.m4a` extraída do .zip.
        public var memosDir: URL
    }

    /// Lê um backup (.zip, ou só o .json dos backups antigos). Só extrai os nomes permitidos.
    public func openBackup(_ url: URL) throws -> OpenedBackup {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString)", isDirectory: true)
        let pdfDir = temp.appendingPathComponent("scores", isDirectory: true)
        try fm.createDirectory(at: pdfDir, withIntermediateDirectories: true)

        let head = try FileHandle(forReadingFrom: url).readHandle(count: 2)
        guard head == Data("PK".utf8) else {
            return OpenedBackup(data: try LibraryData.decode(Data(contentsOf: url)), pdfDir: pdfDir, memosDir: temp.appendingPathComponent("memos"))
        }
        let archive = try Archive(url: url, accessMode: .read)
        var json: Data?
        for entry in archive where entry.type == .file && Self.allowedEntry.matches(entry.path) {
            if entry.path == "backup.json" {
                var d = Data()
                _ = try archive.extract(entry) { d.append($0) }
                json = d
            } else {
                _ = try archive.extract(entry, to: temp.appendingPathComponent(entry.path))
            }
        }
        guard let json else { throw LibraryData.FormatError.notABackup }
        return OpenedBackup(data: try LibraryData.decode(json), pdfDir: pdfDir, memosDir: temp.appendingPathComponent("memos"))
    }

    /// Junta o backup à biblioteca e grava. Os PDFs são copiados antes de gravar: se algo falhar,
    /// a biblioteca salva não muda.
    public func restore(_ backup: OpenedBackup, into library: LibraryData,
                        strategy: ConflictStrategy) throws -> BackupPlanner.Merge {
        let merge = BackupPlanner.merge(backup.data, into: library, strategy: strategy)
        let fm = FileManager.default
        try fm.createDirectory(at: scoresDir, withIntermediateDirectories: true)
        let new = Set(merge.newScoreIds)
        // Também repõe o PDF de uma partitura que está na biblioteca mas perdeu o arquivo.
        for id in backup.data.scores.map(\.id) where new.contains(id) || !fm.fileExists(atPath: pdfURL(id).path) {
            let from = backup.pdfDir.appendingPathComponent("\(id).pdf")
            guard fm.fileExists(atPath: from.path) else { continue }
            try? fm.removeItem(at: pdfURL(id))
            try fm.copyItem(at: from, to: pdfURL(id))
        }
        for (incoming, final) in merge.songIdMap {
            let from = backup.memosDir.appendingPathComponent(incoming)
            guard let names = try? fm.contentsOfDirectory(atPath: from.path), !names.isEmpty else { continue }
            try fm.createDirectory(at: memosDir(final), withIntermediateDirectories: true)
            for name in names where !fm.fileExists(atPath: memosDir(final).appendingPathComponent(name).path) {
                try fm.copyItem(at: from.appendingPathComponent(name), to: memosDir(final).appendingPathComponent(name))
            }
        }
        try save(merge.library)
        try? fm.removeItem(at: backup.pdfDir.deletingLastPathComponent())
        return merge
    }
}

private extension FileHandle {
    func readHandle(count: Int) throws -> Data {
        defer { try? close() }
        return try read(upToCount: count) ?? Data()
    }
}
