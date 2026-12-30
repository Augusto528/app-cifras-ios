import CifrasCore
import SwiftUI

/// Importa os links colados: lê um por vez, revisa um a um e mostra o resumo.
struct LinkBatchView: View {
    var folderId: String?
    var onDone: () -> Void
    @Environment(LibraryModel.self) private var library
    @State private var batch: LinkBatch
    @State private var category: String?
    @State private var error: String?

    init(links: [SongLink], folderId: String?, onDone: @escaping () -> Void) {
        self.folderId = folderId; self.onDone = onDone
        _batch = State(initialValue: LinkBatch(links))
    }

    var body: some View {
        Group {
            if let i = batch.nextToFetch {
                reading(i)
            } else if let i = batch.reviewIndex, let draft = batch.items[i].draft {
                ImportPreviewView(draft: draft, folderId: folderId, batch: controls(i), onSaved: { saved in
                    batch.review(.saved, draft: saved)
                    // Um link só: salvou, acabou; o resumo não diria nada novo.
                    if batch.items.count == 1 { onDone() }
                }).id(i)
            } else {
                summary
            }
        }
        .navigationBarBackButtonHidden(batch.isDone)
        .alert("Importar", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
    }

    private func reading(_ i: Int) -> some View {
        VStack(spacing: 16) {
            Text("Lendo \(i + 1) de \(batch.items.count) links…").font(.headline)
            ProgressView(value: Double(i), total: Double(batch.items.count)).frame(maxWidth: 360)
            Text(batch.items[i].link.title.isEmpty ? batch.items[i].link.url : batch.items[i].link.title).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { LinkReader(link: batch.items[i].link) { batch.fetched(i, pageText: $0) }.id(i) }
        .clipped()
        .navigationTitle("Importar links")
    }

    private func controls(_ i: Int) -> ImportPreviewView.Batch {
        let title = batch.items.count == 1 ? "Prévia" : "Revisar \(i + 1) de \(batch.items.count)"
        return .init(title: title, category: $category, skip: { batch.review(.skipped, draft: $0) }, saveAll: saveAll)
    }

    private func saveAll(_ current: ImportDraft) {
        var next = batch
        let songs = next.saveAll(current: current, library: library.summaries).map { $0.makeSong(groupId: category, folderId: folderId, now: LibraryModel.nowMs) }
        do {
            // Tudo de uma vez: se a gravação falhar, nada entra e a revisão continua onde estava.
            try library.update { $0.songs += songs }
            batch = next
        } catch { self.error = error.localizedDescription }
    }

    private var summary: some View {
        List {
            ForEach(Array(batch.items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 12) {
                    let (icon, color, text) = Self.describe(item.status)
                    Image(systemName: icon).foregroundStyle(color)
                    VStack(alignment: .leading) {
                        Text([item.draft?.title, item.link.title, item.link.url].compactMap { $0 }.first { !$0.isEmpty } ?? "").font(.headline).lineLimit(1)
                        Text(text).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            if batch.items.contains(where: { $0.status == .failed }) {
                Text("Alguns sites recusam a leitura automática. Nesse caso, abra a música no navegador do app ou cole o texto.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Resumo")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Concluir", action: onDone) } }
    }

    private static func describe(_ s: LinkBatch.Status) -> (String, Color, String) {
        switch s {
        case .saved: ("checkmark.circle.fill", .green, "Salva")
        case .skipped: ("arrow.uturn.right.circle", .secondary, "Pulada")
        case .duplicate: ("doc.on.doc", .orange, "Já estava na biblioteca, não salva")
        case .failed: ("xmark.circle", .red, "Não encontrei a cifra nessa página")
        case .waiting, .ready: ("clock", .secondary, "Na fila")
        }
    }
}
