import CifrasCore
import SwiftUI
import UniformTypeIdentifiers

/// Biblioteca de partituras (4.3): cartões de PDF com miniatura, busca, favoritas, pastas e separadores.
struct ScoresScreen: View {
    @Environment(LibraryModel.self) private var library

    @State private var filters = LibraryFilters()
    @State private var folderId: String?
    @State private var route: ViewerRoute?
    @State private var importing = false
    @State private var renaming: Score?
    @State private var newTitle = ""
    @State private var deleting: Score?
    @State private var addToSetlist: [String]?
    @State private var error: String?

    private var tree: FolderTree { FolderTree(library.data.folders) }
    private var errorShown: Binding<Bool> { Binding(get: { error != nil }, set: { if !$0 { error = nil } }) }
    private var renamingShown: Binding<Bool> { Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }) }
    private var deletingShown: Binding<Bool> { Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }) }

    private var visible: [Score] {
        var scores = library.data.scores
        if filters.query.isNotBlankUI {
            let q = TextNormalizer.normalize(filters.query)
            scores = scores.filter { TextNormalizer.normalize($0.title + " " + $0.artist).contains(q) }
        } else if let folderId {
            let members = library.data.folderLinks.scoresUnder(tree, folderId)
            scores = scores.filter { members.contains($0.id) }
        }
        return LibrarySearch.filterScores(scores, filters)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    folderBar
                    if library.data.scores.isEmpty { empty } else { sections }
                }
                .padding()
            }
            .navigationTitle("Partituras")
            .searchable(text: $filters.query, prompt: "Pesquisar partituras")
            .toolbar { toolbar }
            .navigationDestination(item: $route) { SongViewerView(route: $0) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): importAll(urls)
                case .failure(let e): error = e.localizedDescription
                }
            }
            .sheet(item: Binding(get: { addToSetlist.map(SongIds.init) }, set: { if $0 == nil { addToSetlist = nil } })) { target in
                AddToSetlistSheet(ids: target.ids)
            }
            .alert("Renomear partitura", isPresented: renamingShown) {
                TextField("Título", text: $newTitle)
                Button("Salvar") { rename() }
                Button("Cancelar", role: .cancel) {}
            }
            .alert("Excluir \"\(deleting?.title ?? "")\"?", isPresented: deletingShown) {
                Button("Excluir", role: .destructive) { if let d = deleting { run { try library.deleteScores([d.id]) } } }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("O PDF sai do app e a partitura sai dos repertórios.") }
            .alert("Não foi possível", isPresented: errorShown) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu("Filtros", systemImage: filters.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
                Toggle("Só favoritas", isOn: $filters.favoritesOnly)
                Toggle("Nunca tocadas", isOn: $filters.neverPlayed)
                Picker("Ordem", selection: $filters.sort) {
                    Text("Título").tag(LibrarySort.title); Text("Artista").tag(LibrarySort.artist)
                    Text("Recentes").tag(LibrarySort.recent); Text("Mais tocadas").tag(LibrarySort.mostPlayed)
                }
            }
            Button("Importar PDF", systemImage: "plus") { importing = true }
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Nenhuma partitura", systemImage: "doc.richtext")
        } description: {
            Text("Importe PDFs de até 50 MB para ler, anotar com a Apple Pencil e usar nos repertórios.")
        } actions: {
            Button("Importar PDF") { importing = true }.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder private var sections: some View {
        let scores = visible
        if scores.isEmpty {
            Text("Nada encontrado.").foregroundStyle(.secondary)
        } else {
            ForEach(Array(LibrarySearch.grouped(scores, groups: library.data.groups, groupOf: \.groupId).enumerated()), id: \.offset) { _, section in
                if let g = section.0 { Text(g.name).font(.title3.bold()).foregroundStyle(Palette.orange) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
                    ForEach(section.1) { card($0) }
                }
            }
        }
    }

    private func card(_ s: Score) -> some View {
        HStack(spacing: 12) {
            ScoreThumbnail(score: s).frame(width: 44, height: 58)
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title).font(.headline).lineLimit(2)
                if !s.artist.isEmpty { Text(s.artist).font(.subheadline).foregroundStyle(.secondary) }
                Text("\(s.pageCount) página\(s.pageCount == 1 ? "" : "s")" + (s.ink.isEmpty ? "" : " · com anotações"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { library.adjustScore(s.id) { $0.isFavorite.toggle() } } label: {
                Image(systemName: s.isFavorite ? "star.fill" : "star").foregroundStyle(s.isFavorite ? .yellow : .secondary)
            }
            .buttonStyle(.plain)
            Button { addToSetlist = [QueueId.score(s.id)] } label: { Image(systemName: "list.bullet.rectangle") }
                .buttonStyle(.plain)
            menu(s)
        }
        .padding(12)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture { route = ViewerRoute(songIds: [QueueId.score(s.id)]) }
    }

    private func menu(_ s: Score) -> some View {
        Menu {
            Button("Renomear", systemImage: "pencil") { newTitle = s.title; renaming = s }
            Menu("Adicionar à pasta", systemImage: "folder") {
                ForEach(tree.flattened()) { f in
                    Button(f.name) { run { try library.update { $0.addScores([s.id], toFolder: f.id) } } }
                }
            }
            if let folderId {
                Button("Tirar desta pasta", systemImage: "folder.badge.minus") {
                    run { try library.update { $0.removeScores([s.id], fromFolder: folderId) } }
                }
            }
            Menu("Separador", systemImage: "rectangle.3.group") {
                ForEach(library.data.groups) { g in Button(g.name) { run { try library.update { $0.setScoreGroup([s.id], groupId: g.id) } } } }
                Button("Nenhum") { run { try library.update { $0.setScoreGroup([s.id], groupId: nil) } } }
            }
            Button("Excluir", systemImage: "trash", role: .destructive) { deleting = s }
        } label: {
            Image(systemName: "ellipsis").padding(6).contentShape(Rectangle())
        }
    }

    private var folderBar: some View {
        let folders = tree.children(folderId)
        return Group {
            if folderId != nil || !folders.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        if let current = folderId {
                            Button { folderId = tree[current]?.parentId } label: { Label("Voltar", systemImage: "chevron.left") }
                                .buttonStyle(.bordered)
                            Text(tree[current]?.name ?? "").font(.headline)
                        }
                        ForEach(folders) { f in
                            Button { folderId = f.id } label: {
                                HStack(spacing: 6) {
                                    Circle().fill(f.color.map(Color.init(argb:)) ?? Palette.orange).frame(width: 10, height: 10)
                                    Text(f.name)
                                }
                                .padding(.horizontal, 14).frame(height: 40)
                                .background(.regularMaterial, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func importAll(_ urls: [URL]) {
        var failures: [String] = []
        for url in urls {
            do {
                let score = try library.importScore(from: url)
                if let folderId { try library.update { $0.addScores([score.id], toFolder: folderId) } }
            } catch { failures.append(error.localizedDescription) }
        }
        if !failures.isEmpty { error = failures.joined(separator: "\n") }
    }

    private func rename() {
        let title = newTitle.trimmingCharacters(in: .whitespaces)
        guard let target = renaming, !title.isEmpty else { return }
        library.adjustScore(target.id) { $0.title = title; $0.updatedAt = LibraryModel.nowMs }
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

/// Miniatura da primeira página.
struct ScoreThumbnail: View {
    let score: Score
    @Environment(LibraryModel.self) private var library
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit() } else {
                Image(systemName: "doc.richtext").foregroundStyle(.secondary)
            }
        }
        .background(Color.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 4))
        .task(id: score.id) { image = await ScoreImages.thumbnail(library.pdfURL(score.id), id: score.id) }
    }
}

/// "Ligar a uma partitura": escolhe o PDF que acompanha a cifra (ou desliga).
struct ScorePickerSheet: View {
    let song: Song
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var scores: [Score] {
        let q = TextNormalizer.normalize(query)
        let all = library.data.scores.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        return q.isEmpty ? all : all.filter { TextNormalizer.normalize($0.title + " " + $0.artist).contains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if song.scoreId != nil {
                    Button("Desligar da partitura", role: .destructive) { link(nil) }
                }
                ForEach(scores) { s in
                    Button { link(s.id) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(s.title).font(.headline)
                                if !s.artist.isEmpty { Text(s.artist).font(.subheadline).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if song.scoreId == s.id { Image(systemName: "checkmark").foregroundStyle(Palette.orange) }
                        }
                    }
                    .buttonStyle(.plain)
                }
                if library.data.scores.isEmpty { Text("Importe uma partitura na aba Partituras.").foregroundStyle(.secondary) }
            }
            .searchable(text: $query, prompt: "Pesquisar partituras")
            .navigationTitle("Ligar a uma partitura")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }

    private func link(_ scoreId: String?) {
        try? library.update { $0.link(song: song.id, toScore: scoreId) }
        dismiss()
    }
}
