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

    // MARK: Backup

    /// Nomes aceitos dentro do .zip (proteção contra caminhos maliciosos, como no Android).
    static let allowedEntry = Rx(#"backup\.json|scores/[A-Za-z0-9_-]+\.pdf"#)

    /// Cria o .zip do backup em `backups/backup-AAAA-MM-DD-HHmm.zip` e apaga os mais antigos que os 5 últimos.
    public func makeBackup(_ library: LibraryData, now: Date = Date(), appVersion: String? = nil) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: backupsDir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmm"
        let url = backupsDir.appendingPathComponent("backup-\(f.string(from: now)).zip")
        try? fm.removeItem(at: url)

        var data = library
        data.exportedAt = Int64(now.timeIntervalSince1970 * 1000)
        data.appVersion = appVersion
        try writeArchive(data, to: url)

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
    }

    /// Backup aberto e pronto para juntar à biblioteca: os PDFs ficam numa pasta temporária.
    public struct OpenedBackup: Sendable {
        public var data: LibraryData
        public var pdfDir: URL
    }

    /// Lê um backup (.zip, ou só o .json dos backups antigos). Só extrai os nomes permitidos.
    public func openBackup(_ url: URL) throws -> OpenedBackup {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString)", isDirectory: true)
        let pdfDir = temp.appendingPathComponent("scores", isDirectory: true)
        try fm.createDirectory(at: pdfDir, withIntermediateDirectories: true)

        let head = try FileHandle(forReadingFrom: url).readHandle(count: 2)
        guard head == Data("PK".utf8) else {
            return OpenedBackup(data: try LibraryData.decode(Data(contentsOf: url)), pdfDir: pdfDir)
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
        return OpenedBackup(data: try LibraryData.decode(json), pdfDir: pdfDir)
    }

    /// Junta o backup à biblioteca e grava. Os PDFs são copiados antes de gravar: se algo falhar,
    /// a biblioteca salva não muda.
    public func restore(_ backup: OpenedBackup, into library: LibraryData,
                        strategy: ConflictStrategy) throws -> BackupPlanner.Merge {
        let merge = BackupPlanner.merge(backup.data, into: library, strategy: strategy)
        let fm = FileManager.default
        try fm.createDirectory(at: scoresDir, withIntermediateDirectories: true)
        for id in merge.newScoreIds {
            let from = backup.pdfDir.appendingPathComponent("\(id).pdf")
            guard fm.fileExists(atPath: from.path) else { continue }
            try? fm.removeItem(at: pdfURL(id))
            try fm.copyItem(at: from, to: pdfURL(id))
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
