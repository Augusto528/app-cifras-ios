import CifrasCore
import SwiftUI
import UniformTypeIdentifiers

/// Lista simples das músicas salvas, com backup e restauração (etapa 2).
/// A biblioteca completa (busca, pastas, filtros) vem na etapa 3.
struct LibraryView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    let open: (Song) -> Void

    @State private var backupURL: URL?
    @State private var importing = false
    @State private var pending: LibraryFiles.OpenedBackup?
    @State private var pendingConflicts = 0
    @State private var message: String?

    private var songs: [Song] {
        library.data.songs.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            List {
                if let error = library.loadError {
                    Text(error).foregroundStyle(.red)
                }
                Section("Músicas (\(songs.count))") {
                    if songs.isEmpty {
                        Text("Nenhuma música salva. Cole uma cifra e toque em Salvar.").foregroundStyle(.secondary)
                    }
                    ForEach(songs) { song in
                        Button { open(song); dismiss() } label: {
                            VStack(alignment: .leading) {
                                Text(song.title).font(.headline)
                                Text([song.artist, song.originalKey.map { "Tom \($0)" } ?? ""]
                                    .filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                    .onDelete { offsets in
                        run { try library.delete(songIds: Set(offsets.map { songs[$0].id })) }
                    }
                }
                Section {
                    Button("Fazer backup", systemImage: "archivebox") {
                        run { backupURL = try library.makeBackup() }
                    }
                    if let backupURL {
                        ShareLink(item: backupURL) {
                            Label("Enviar \(backupURL.lastPathComponent) (Google Drive, Arquivos…)",
                                  systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("Restaurar backup", systemImage: "arrow.counterclockwise") { importing = true }
                } header: {
                    Text("Backup e restauração")
                } footer: {
                    Text("O backup é um .zip no mesmo formato do app Android. As 5 últimas cópias ficam em Arquivos → No Meu iPad → Cifras → backups.")
                }
            }
            .navigationTitle("Biblioteca")
            .toolbar { Button("Fechar") { dismiss() } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.zip, .json]) { result in
                run {
                    let opened = try library.openBackup(result.get())
                    let plan = BackupPlanner.plan(opened.data, existing: library.data.songs)
                    if plan.conflicts.isEmpty {
                        finish(try library.restore(opened, strategy: .skip))
                    } else {
                        pendingConflicts = plan.conflicts.count
                        pending = opened
                    }
                }
            }
            .confirmationDialog(
                "\(pendingConflicts) música(s) do backup já existem com outra versão",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                titleVisibility: .visible
            ) {
                Button("Manter as da biblioteca") { resolve(.skip) }
                Button("Substituir pelas do backup", role: .destructive) { resolve(.replace) }
                Button("Manter as duas") { resolve(.keepBoth) }
                Button("Cancelar", role: .cancel) { pending = nil }
            }
            .alert("Cifras", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }

    private func resolve(_ strategy: ConflictStrategy) {
        guard let backup = pending else { return }
        pending = nil
        run { finish(try library.restore(backup, strategy: strategy)) }
    }

    private func finish(_ merge: BackupPlanner.Merge) {
        message = "Backup restaurado: \(merge.addedSongs) música(s) nova(s), \(merge.replacedSongs) substituída(s), "
            + "\(merge.newScoreIds.count) partitura(s) nova(s)."
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { message = error.localizedDescription }
    }
}
