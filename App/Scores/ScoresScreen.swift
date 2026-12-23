import CifrasCore
import SwiftUI
import UniformTypeIdentifiers

/// Biblioteca de partituras (4.3): capas com a primeira página, busca, favoritas, pastas e categorias.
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
    @State private var showCalendar = false
    @State private var showSettings = false
    @State private var showCategories = false

    private var tree: FolderTree { FolderTree(library.data.folders) }
    private var errorShown: Binding<Bool> { Binding(get: { error != nil }, set: { if !$0 { error = nil } }) }
    private var renamingShown: Binding<Bool> { Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }) }
    private var deletingShown: Binding<Bool> { Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }) }

    private var atHome: Bool { folderId == nil && !filters.query.isNotBlankUI }

    private var visible: [Score] {
        atHome ? LibrarySearch.inGroup(listed, tab: library.category, groups: library.data.groups, groupOf: \.groupId) : listed
    }

    /// Partituras da tela, antes da aba de categoria.
    private var listed: [Score] {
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
                    quickRow
                    if !filters.query.isNotBlankUI {
                        FolderStrip(folderId: $folderId) { library.data.folderLinks.scoresIn($0.id).count + tree.children($0.id).count }
                    }
                    if atHome { CategoryTabs(groupIds: listed.map(\.groupId)) }
                    if library.data.scores.isEmpty { empty } else { covers }
                }
                .padding(.horizontal).padding(.bottom, 100)
            }
            .overlay(alignment: .bottomTrailing) {
                PlusMenu {
                    Button("Importar partitura (PDF)", systemImage: "doc.badge.plus") { importing = true }
                    Button("Categorias", systemImage: "tag") { showCategories = true }
                }
            }
            .homeDestinations(calendar: $showCalendar, settings: $showSettings)
            .sheet(isPresented: $showCategories) { CategoriesView() }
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
        ToolbarItemGroup(placement: .primaryAction) { HomeButtons(calendar: $showCalendar, settings: $showSettings) }
    }

    private var quickRow: some View {
        QuickRow(recent: LibrarySearch.recentScores(library.data.scores).map { .init(id: $0.id, title: $0.title, detail: nil) },
                 mostPlayed: LibrarySearch.mostPlayedScores(library.data.scores).map { .init(id: $0.id, title: $0.title, detail: "\($0.playCount)×") },
                 showItems: atHome, open: { route = ViewerRoute(songIds: [QueueId.score($0)]) }) {
            Menu("Filtros", systemImage: filters.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
                Toggle("Só favoritas", isOn: $filters.favoritesOnly)
                Toggle("Nunca tocadas", isOn: $filters.neverPlayed)
                Picker("Ordem", selection: $filters.sort) {
                    Text("Título").tag(LibrarySort.title); Text("Artista").tag(LibrarySort.artist)
                    Text("Recentes").tag(LibrarySort.recent); Text("Mais tocadas").tag(LibrarySort.mostPlayed)
                }
            }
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

    @ViewBuilder private var covers: some View {
        let scores = visible
        if scores.isEmpty {
            Text("Nada encontrado.").foregroundStyle(.secondary)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12, alignment: .top)], spacing: 12) {
                ForEach(scores) { cover($0) }
            }
        }
    }

    private func cover(_ s: Score) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ScoreCover(score: s)
                .overlay(alignment: .topTrailing) {
                    if s.isFavorite {
                        Button("Tirar dos favoritos", systemImage: "star.fill") { library.adjustScore(s.id) { $0.isFavorite = false } }
                            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Palette.favorite)
                            .padding(8).background(.regularMaterial, in: Circle()).padding(6)
                    }
                }
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text([s.artist, s.pageCount == 1 ? "1 página" : "\(s.pageCount) páginas", s.ink.isEmpty ? "" : "com anotações"]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                menu(s)
            }
            .padding(.leading, 12).padding(.vertical, 8)
        }
        .cardBackground()
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .onTapGesture { route = ViewerRoute(songIds: [QueueId.score(s.id)]) }
    }

    private func menu(_ s: Score) -> some View {
        Menu {
            Button("Adicionar a um repertório", systemImage: "list.bullet.rectangle") { addToSetlist = [QueueId.score(s.id)] }
            Button("Renomear", systemImage: "pencil") { newTitle = s.title; renaming = s }
            if !s.isFavorite { Button("Adicionar aos favoritos", systemImage: "star") { library.adjustScore(s.id) { $0.isFavorite = true } } }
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
            CategoryMenu { id in run { try library.update { $0.setScoreGroup([s.id], groupId: id) } } }
            Button("Excluir", systemImage: "trash", role: .destructive) { deleting = s }
        } label: {
            Image(systemName: "ellipsis").frame(width: 36, height: 36).contentShape(Rectangle())
        }
        .accessibilityLabel("Opções de \(s.title)")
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

/// Capa: a primeira página, cortada a partir do topo.
struct ScoreCover: View {
    let score: Score
    @Environment(LibraryModel.self) private var library
    @State private var image: UIImage?

    var body: some View {
        Color.white.aspectRatio(0.85, contentMode: .fit)
            .overlay(alignment: .top) {
                if let image { Image(uiImage: image).resizable().scaledToFill() } else {
                    Image(systemName: "doc.richtext").font(.largeTitle).foregroundStyle(.gray).frame(maxHeight: .infinity)
                }
            }
            .clipped()
            .contentShape(Rectangle())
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
                            if song.scoreId == s.id { Image(systemName: "checkmark").foregroundStyle(.area) }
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
