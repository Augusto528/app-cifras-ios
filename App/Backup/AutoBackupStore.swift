import CifrasCore
import SwiftUI
import UniformTypeIdentifiers

/// Backup automático (4.10): cópia local a cada 20 horas (5 últimas) e, se escolhida uma pasta
/// (por exemplo, do Google Drive em Arquivos), o .zip é regravado lá no intervalo escolhido.
@MainActor
enum AutoBackupStore {
    static let intervalKey = "autoBackup.interval"
    nonisolated static let folderKey = "autoBackup.folder"
    static let folderNameKey = "autoBackup.folderName"
    static let lastKey = "autoBackup.last"
    static let lastLocalKey = "autoBackup.lastLocal"
    static let errorKey = "autoBackup.error"
    nonisolated static let fileName = "Cifras-backup.zip"

    static func setFolder(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let d = UserDefaults.standard
        d.set(try url.bookmarkData(), forKey: folderKey)
        d.set(url.lastPathComponent, forKey: folderNameKey)
        d.removeObject(forKey: errorKey)
        if d.string(forKey: intervalKey) == nil { d.set(AutoBackupInterval.daily.rawValue, forKey: intervalKey) }
    }

    static func turnOff() {
        let d = UserDefaults.standard
        for k in [folderKey, folderNameKey, lastKey, errorKey] { d.removeObject(forKey: k) }
    }

    private static var running = false

    /// Chamado ao abrir e ao sair do app; `force` ignora o intervalo ("Fazer agora"). O .zip é montado fora
    /// da tela principal (com PDFs grandes leva segundos), e o iOS é avisado para não suspender o app no meio.
    static func run(_ library: LibraryModel, force: Bool = false) {
        guard library.loadError == nil else { return }
        let d = UserDefaults.standard
        let now = LibraryModel.nowMs
        let hasContent = !(library.data.songs.isEmpty && library.data.scores.isEmpty && library.data.setlists.isEmpty)
        guard hasContent, !running else { return }

        let local = AutoBackup.localDue(last: d.object(forKey: lastLocalKey) as? Int64, now: now)
        let interval = AutoBackupInterval(rawValue: d.string(forKey: intervalKey) ?? "") ?? .daily
        let due = force || AutoBackup.due(last: d.object(forKey: lastKey) as? Int64, now: now, interval: interval)
        let bookmark = due ? d.data(forKey: folderKey) : nil
        guard local || bookmark != nil else { return }

        running = true
        let files = library.files, data = library.data, version = LibraryModel.appVersion
        let background = UIApplication.shared.beginBackgroundTask(withName: "Backup")
        Task {
            if local, await Task.detached(operation: { (try? files.makeBackup(data, appVersion: version)) != nil }).value {
                d.set(now, forKey: lastLocalKey)
            }
            if let bookmark {
                do {
                    try await Task.detached { try export(data, files, version, now: now, bookmark: bookmark) }.value
                    d.set(now, forKey: lastKey)
                    d.removeObject(forKey: errorKey)
                } catch {
                    d.set("Não consegui gravar o backup na pasta: \(error.localizedDescription)", forKey: errorKey)
                }
            }
            running = false
            UIApplication.shared.endBackgroundTask(background)
        }
    }

    nonisolated private static func export(_ library: LibraryData, _ files: LibraryFiles, _ version: String?, now: Int64, bookmark: Data) throws {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        if stale, let fresh = try? folder.bookmarkData() { UserDefaults.standard.set(fresh, forKey: folderKey) }

        var data = library
        data.exportedAt = now
        data.appVersion = version
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try files.writeArchive(data, to: tmp)

        let destination = folder.appendingPathComponent(fileName)
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinationError) { url in
            do {
                try? FileManager.default.removeItem(at: url)
                try FileManager.default.copyItem(at: tmp, to: url)
            } catch { copyError = error }
        }
        if let error = coordinationError ?? copyError { throw error }
    }
}

/// Configurações → Backup automático.
struct AutoBackupSection: View {
    @Environment(LibraryModel.self) private var library
    @AppStorage(AutoBackupStore.intervalKey) private var interval = AutoBackupInterval.daily.rawValue
    @AppStorage(AutoBackupStore.folderNameKey) private var folderName = ""
    @AppStorage(AutoBackupStore.lastKey) private var last = 0.0
    @AppStorage(AutoBackupStore.errorKey) private var error = ""
    @State private var choosing = false
    @State private var confirmOff = false
    @State private var failure: String?

    var body: some View {
        Section {
            if folderName.isEmpty {
                Button("Escolher a pasta do backup", systemImage: "folder.badge.plus") { choosing = true }
            } else {
                LabeledContent("Pasta", value: folderName)
                Picker("Quando", selection: $interval) {
                    Text("Sempre que sair do app").tag(AutoBackupInterval.always.rawValue)
                    Text("No máximo uma vez por dia").tag(AutoBackupInterval.daily.rawValue)
                    Text("No máximo uma vez por semana").tag(AutoBackupInterval.weekly.rawValue)
                }
                if last > 0 {
                    LabeledContent("Último", value: Date(timeIntervalSince1970: last / 1000).formatted(date: .abbreviated, time: .shortened))
                }
                Button("Fazer agora", systemImage: "arrow.triangle.2.circlepath") { AutoBackupStore.run(library, force: true) }
                Button("Trocar a pasta", systemImage: "folder") { choosing = true }
                Button("Desligar", systemImage: "xmark.circle", role: .destructive) { confirmOff = true }
            }
            if !error.isEmpty { Text(error).font(.callout).foregroundStyle(.red) }
        } header: {
            Text("Backup automático")
        } footer: {
            Text("Escolha uma pasta do Google Drive (ou outra) em Arquivos. O app regrava \(AutoBackupStore.fileName) ali ao abrir e ao sair, no intervalo escolhido.")
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            do { try AutoBackupStore.setFolder(try result.get()); AutoBackupStore.run(library, force: true) }
            catch { failure = error.localizedDescription }
        }
        .alert("Desligar o backup automático?", isPresented: $confirmOff) {
            Button("Desligar", role: .destructive) { AutoBackupStore.turnOff() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("O arquivo que já está na pasta continua lá.") }
        .alert("Não foi possível", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") {}
        } message: { Text(failure ?? "") }
    }
}
