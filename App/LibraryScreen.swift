import CifrasCore
import SwiftUI

/// Para onde o leitor vai: uma fila de músicas (uma só, ou um repertório/pasta) e a posição inicial.
struct ViewerRoute: Hashable, Identifiable {
    let id = UUID()
    var songIds: [String]
    var index = 0
    var setlistId: String?
    /// Com repertório: posição de cada música da fila dentro dos itens do repertório.
    var itemIndexes: [Int] = []
}

struct SongIds: Identifiable { let ids: [String]; var id: String { ids.joined(separator: ",") } }

/// Biblioteca ("Cifras", 4.2): busca, filtros, pastas, categorias, versões e seleção múltipla.
struct LibraryScreen: View {
    @Environment(LibraryModel.self) private var library

    @State private var filters = LibraryFilters()
    @State private var folderId: String?
    @State private var showFilters = false
    @State private var selecting = false
    @State private var selection = Set<String>()
    @State private var route: ViewerRoute?
    @State private var editing: Song?
    @State private var creating = false
    @State private var importing = false
    @State private var addToSetlist: [String]?
    @State private var showSettings = false
    @State private var showStage = false
    @State private var showGroups = false
    @State private var folderPrompt: FolderPrompt?
    @State private var folderName = ""
    @State private var deleting: Set<String>?
    @State private var showCalendar = false
    @State private var openSetlist: String?
    @State private var addingToFolder = false
    @State private var deletingFolder = false
    @State private var error: String?
    @AppStorage(Prefs.libraryPreview) private var previewOn = true
    @State private var previewId: String?
    @State private var width: CGFloat = 0

    struct FolderPrompt: Identifiable {
        let id = UUID()
        var renaming: String?
        var parent: String?
    }

    private var folderPromptShown: Binding<Bool> {
        Binding(get: { folderPrompt != nil }, set: { if !$0 { folderPrompt = nil } })
    }
    private var deletingShown: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    }
    private var errorShown: Binding<Bool> {
        Binding(get: { error != nil }, set: { if !$0 { error = nil } })
    }

    private var deleteTitle: String { "Excluir \(deleting?.count ?? 0) música(s)?" }

    private var summaries: [SongSummary] { library.summaries }
    private var tree: FolderTree { FolderTree(library.data.folders) }

    /// Tela larga (≥ 600 pt, como no Android) com a opção ligada: tocar mostra a prévia ao lado.
    private var split: Bool { previewOn && width >= 600 }
    private var previewed: Song? { split ? previewId.flatMap(library.song) : nil }

    /// Início sem pesquisa: é onde aparecem as pílulas rápidas e as abas de categoria.
    private var atHome: Bool { folderId == nil && !filters.query.isNotBlankUI }

    /// Músicas da tela, antes da aba de categoria.
    private var listed: [SongSummary] {
        let members = folderId.map { library.data.folderLinks.songsIn($0) }
        return LibrarySearch.filter(LibrarySearch.inFolder(summaries, members: members, filters), filters)
    }

    private var visible: [SongSummary] {
        atHome ? LibrarySearch.inGroup(listed, tab: library.category, groups: library.data.groups, groupOf: \.groupId) : listed
    }

    var body: some View {
        NavigationStack {
            let list = visible
            let versions = LibrarySearch.versionCounts(summaries)
            HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if atHome { upcomingPills }
                    quickRow
                    if !filters.query.isNotBlankUI {
                        FolderStrip(folderId: $folderId) { library.data.folderLinks.songsIn($0.id).count + tree.children($0.id).count }
                    }
                    if atHome { CategoryTabs(groupIds: listed.map(\.groupId)) }
                    if list.isEmpty { empty } else { grid(list, versions: versions) }
                }
                .padding(.horizontal)
                .padding(.bottom, 100)
            }
            .overlay(alignment: .bottomTrailing) { if !selecting { plusMenu } }
            .frame(width: previewed == nil ? nil : width * 0.46)
            // Prévia lateral (4.2): lista 46%, cifra tocada 54%.
            if let song = previewed {
                Divider()
                SongPreviewPane(song: song, onOpen: { open(song.id, in: [song.id]) }, onClose: { previewId = nil })
            }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .searchable(text: $filters.query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Pesquisar por título, artista ou trecho da letra")
            .navigationTitle(selecting ? "\(selection.count) selecionada(s)" : (folderId.flatMap { tree[$0]?.name } ?? "Cifras"))
            .toolbar { toolbar }
            .navigationDestination(item: $route) { SongViewerView(route: $0) }
            .navigationDestination(item: $openSetlist) { SetlistDetailView(setlistId: $0) }
            .homeDestinations(calendar: $showCalendar, settings: $showSettings)
            .sheet(isPresented: $addingToFolder) { if let folderId { ItemPickerSheet(target: .folder(folderId)) } }
            .sheet(item: $editing) { SongEditorView(original: $0) }
            .sheet(isPresented: $creating) { SongEditorView(original: nil, folderId: folderId) }
            .sheet(item: Binding(get: { addToSetlist.map { SongIds(ids: $0) } }, set: { addToSetlist = $0?.ids })) { target in
                AddToSetlistSheet(ids: target.ids) { selecting = false; selection = [] }
            }
            .sheet(isPresented: $importing) { ImportView(folderId: folderId) }
            .sheet(isPresented: $showStage) { StageSyncSheet() }
            .sheet(isPresented: $showGroups) { CategoriesView() }
            .alert(folderPrompt?.renaming == nil ? "Nova pasta" : "Renomear pasta", isPresented: folderPromptShown, presenting: folderPrompt) { prompt in
                TextField("Nome", text: $folderName)
                Button("Salvar") { saveFolder(prompt) }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog(deleteTitle, isPresented: deletingShown, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) {
                    if let ids = deleting { run { try library.update { $0.deleteSongs(ids) } } }
                    deleting = nil; selection = []; selecting = false
                }
            }
            .confirmationDialog("Excluir a pasta \"\(folderId.flatMap { tree[$0]?.name } ?? "")\"?", isPresented: $deletingFolder, titleVisibility: .visible) {
                Button("Excluir pasta", role: .destructive) {
                    guard let id = folderId else { return }
                    let parent = tree[id]?.parentId
                    run { try library.update { $0.deleteFolder(id) } }
                    folderId = parent
                }
            } message: { Text("As músicas e partituras continuam na biblioteca.") }
            .alert("Cifras", isPresented: errorShown) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }

    // MARK: Partes da tela

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if selecting {
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { selecting = false; selection = [] } }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Selecionar tudo") { selection = Set(visible.map(\.id)) }
                Menu("Ações", systemImage: "ellipsis.circle") { selectionMenu }
            }
        } else {
            ToolbarItemGroup(placement: .primaryAction) {
                if let folderId {
                    Button("Tocar a pasta", systemImage: "play.fill") {
                        let ids = visible.map(\.id)
                        if !ids.isEmpty { route = ViewerRoute(songIds: ids) }
                    }
                    Menu("Pasta", systemImage: "folder") {
                        Button("Renomear") { promptFolder(renaming: folderId) }
                        Button("Nova subpasta") { promptFolder(renaming: nil, parent: folderId) }
                        Button("Excluir pasta", role: .destructive) { deletingFolder = true }
                    }
                }
                Button("Palco sincronizado", systemImage: StageSync.shared.role == .leading ? "wifi.circle.fill" : "wifi") { showStage = true }
                HomeButtons(calendar: $showCalendar, settings: $showSettings)
            }
        }
    }

    private var plusMenu: some View {
        PlusMenu {
            if folderId != nil { Button("Adicionar da biblioteca", systemImage: "text.badge.plus") { addingToFolder = true } }
            Button("Adicionar música", systemImage: "music.note") { creating = true }
            Button("Importar música", systemImage: "square.and.arrow.down") { importing = true }
            Button("Nova pasta", systemImage: "folder.badge.plus") { promptFolder(renaming: nil) }
            Button("Categorias", systemImage: "tag") { showGroups = true }
        }
    }

    @ViewBuilder
    private var selectionMenu: some View {
        Menu("Adicionar à pasta") {
            ForEach(tree.flattened()) { f in
                Button(f.name) { run { try library.update { $0.addSongs(selection, toFolder: f.id) } } }
            }
        }
        Button("Adicionar ao repertório") { addToSetlist = visible.map(\.id).filter(selection.contains) }
        CategoryMenu { id in run { try library.update { $0.setGroup(selection, groupId: id) } } }
        if let folderId {
            Button("Tirar desta pasta") { run { try library.update { $0.removeSongs(selection, fromFolder: folderId) } } }
        }
        Button("Excluir", role: .destructive) { deleting = selection }
    }

    /// Repertórios de hoje até daqui a 3 dias: tocar abre, ▶ toca em sequência.
    @ViewBuilder private var upcomingPills: some View {
        let next = LibrarySearch.upcomingEvents(library.data.setlists.map { $0.summary(in: library.data) }, today: EpochDay.today)
        if !next.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(next) { s in
                        HStack(spacing: 12) {
                            Button { openSetlist = s.id } label: {
                                HStack(spacing: 12) {
                                    Text(EpochDay.short(s.eventDate ?? 0)).font(.subheadline.monospacedDigit())
                                    Text(s.name).font(.subheadline.bold()).lineLimit(1).frame(maxWidth: .infinity)
                                    Text("\(s.songCount)").font(.subheadline.monospacedDigit())
                                }
                                .frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Button("Tocar \(s.name)", systemImage: "play.fill") {
                                let q = library.data.playQueue(setlist: s.id)
                                if !q.songIds.isEmpty { route = ViewerRoute(songIds: q.songIds, setlistId: s.id, itemIndexes: q.itemIndexes) }
                            }
                            .labelStyle(.iconOnly)
                        }
                        .padding(.horizontal, 16).frame(width: 340)
                        .foregroundStyle(.onAreaContainer)
                        .background(.areaContainer, in: Capsule())
                    }
                }
            }
        }
    }

    private var quickRow: some View {
        QuickRow(recent: LibrarySearch.recent(summaries).map { .init(id: $0.id, title: $0.title, detail: $0.originalKey) },
                 mostPlayed: LibrarySearch.mostPlayed(summaries).map { .init(id: $0.id, title: $0.title, detail: "\($0.playCount)×") },
                 showItems: atHome, open: { open($0, in: [$0]) }) {
            if filters.isActive { Text("\(visible.count) de \(summaries.count)").font(.caption).foregroundStyle(.secondary) }
            Button("Filtros", systemImage: filters.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
                showFilters = true
            }
            .popover(isPresented: $showFilters) { filterPanel }
        }
    }

    private var empty: some View {
        ContentUnavailableView(
            filters.isActive ? "Nenhuma música encontrada" : folderId == nil ? "Biblioteca vazia" : "Pasta vazia",
            systemImage: "music.note",
            description: Text(filters.isActive ? "Tente outra busca ou limpe os filtros."
                              : "Toque em + e adicione a primeira música.")
        )
    }

    private func grid(_ songs: [SongSummary], versions: [String: Int]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
            ForEach(songs) { s in card(s, versions: versions[s.versionRoot]) }
        }
    }

    private func card(_ s: SongSummary, versions: Int?) -> some View {
        let folderColors = (library.song(s.id)?.folderIds ?? []).prefix(4)
            .compactMap { tree[$0] }.map { $0.color.map(Color.init(argb:)) ?? Palette.orange }
        let selected = selection.contains(s.id)
        return HStack(spacing: 12) {
            KeyBadge(text: s.originalKey ?? "–", muted: s.originalKey == nil)
            VStack(alignment: .leading, spacing: 4) {
                Text(s.title).font(.headline).lineLimit(2)
                HStack(spacing: 6) {
                    ForEach(Array(folderColors.enumerated()), id: \.offset) { _, c in Circle().fill(c).frame(width: 8, height: 8) }
                    if !s.artist.isEmpty { Text(s.artist).font(.subheadline).lineLimit(1) }
                    if let versions { Text("\(versions) versões").font(.caption).padding(.horizontal, 6).background(.quaternary, in: Capsule()) }
                    else if let name = s.versionName { Text(name).font(.caption) }
                }
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let bpm = s.bpm { Text("♩ \(bpm)").font(.caption).foregroundStyle(.secondary) }
            if s.isFavorite {
                Button("Tirar dos favoritos", systemImage: "star.fill") { toggleFavorite(s) }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Palette.favorite)
            }
            cardMenu(s)
        }
        .padding(12)
        .frame(minHeight: 68)
        .cardBackground(highlighted: selected || (!selecting && previewed?.id == s.id))
        .onTapGesture {
            if selecting { if selected { selection.remove(s.id) } else { selection.insert(s.id) } }
            else if split { previewId = s.id }
            else { open(s.id, in: [s.id]) }
        }
        .onLongPressGesture { selecting = true; selection.insert(s.id) }
    }

    private func cardMenu(_ s: SongSummary) -> some View {
        Menu {
            Button("Editar", systemImage: "pencil") { editing = library.song(s.id) }
            if !s.isFavorite { Button("Adicionar aos favoritos", systemImage: "star") { toggleFavorite(s) } }
            Menu("Adicionar à pasta", systemImage: "folder") {
                ForEach(tree.flattened()) { f in
                    Button(f.name) { run { try library.update { $0.addSongs([s.id], toFolder: f.id) } } }
                }
            }
            Button("Adicionar ao repertório", systemImage: "list.bullet.rectangle") { addToSetlist = [s.id] }
            CategoryMenu { id in run { try library.update { $0.setGroup([s.id], groupId: id) } } }
            if let folderId {
                Button("Tirar desta pasta", systemImage: "folder.badge.minus") {
                    run { try library.update { $0.removeSongs([s.id], fromFolder: folderId) } }
                }
            }
            Button("Excluir", systemImage: "trash", role: .destructive) { deleting = [s.id] }
        } label: {
            Image(systemName: "ellipsis").frame(width: 36, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Opções de \(s.title)")
    }

    private var filterPanel: some View {
        let keys = LibrarySearch.keys(of: summaries)
        let artists = LibrarySearch.artists(of: summaries.map(\.artist))
        return Form {
            Section("Mostrar") {
                Toggle("Favoritas", isOn: $filters.favoritesOnly)
                Toggle("Nunca tocadas", isOn: $filters.neverPlayed)
            }
            Section("Ordem") {
                Picker("Ordem", selection: $filters.sort) {
                    Text("Título").tag(LibrarySort.title)
                    Text("Artista").tag(LibrarySort.artist)
                    Text("Editadas recentemente").tag(LibrarySort.recent)
                    Text("Mais tocadas").tag(LibrarySort.mostPlayed)
                }
                .pickerStyle(.inline).labelsHidden()
            }
            Section {
                Picker("Tom", selection: $filters.key) {
                    Text("Todos").tag(String?.none)
                    ForEach(keys, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                Picker("Artista", selection: $filters.artist) {
                    Text("Todos").tag(String?.none)
                    ForEach(artists, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            }
            Section {
                Text("\(visible.count) de \(summaries.count)").foregroundStyle(.secondary)
                Button("Limpar") { let q = filters.query; filters = LibraryFilters(); filters.query = q }
            }
        }
        .frame(width: 380, height: 560)
    }

    // MARK: Ações

    private func open(_ id: String, in ids: [String]) {
        route = ViewerRoute(songIds: ids, index: ids.firstIndex(of: id) ?? 0)
    }

    private func toggleFavorite(_ s: SongSummary) {
        library.adjust(s.id) { $0.isFavorite.toggle() }
    }

    private func promptFolder(renaming: String?, parent: String? = nil) {
        folderName = renaming.flatMap { tree[$0]?.name } ?? ""
        folderPrompt = FolderPrompt(renaming: renaming, parent: parent ?? (renaming == nil ? folderId : nil))
    }

    private func saveFolder(_ prompt: FolderPrompt) {
        let name = folderName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        run {
            try library.update { d in
                if let id = prompt.renaming, let i = d.folders.firstIndex(where: { $0.id == id }) {
                    d.folders[i].name = name
                } else {
                    d.folders.append(Folder(id: UUID().uuidString, name: name, parentId: prompt.parent, createdAt: LibraryModel.nowMs))
                }
            }
        }
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

/// Prévia da cifra ao lado da lista, no tom e capo guardados na música, com "Abrir" e fechar.
struct SongPreviewPane: View {
    let song: Song
    let onOpen: () -> Void
    let onClose: () -> Void

    @AppStorage(Prefs.fontSize) private var fontSize = 18.0
    @AppStorage(Prefs.accidental) private var accidentalRaw = AccidentalPreference.auto.rawValue
    @AppStorage(Prefs.degrees) private var degrees = false
    @AppStorage(Prefs.lyricsOnly) private var lyricsOnly = false

    var body: some View {
        let preference = AccidentalPreference(rawValue: accidentalRaw) ?? .auto
        let display = KeyDisplay(originalKey: song.originalKey, content: song.content, capo: song.capo,
                                 steps: song.transposeSteps, playCapo: song.effectivePlayCapo, preference: preference)
        var shown = display.shownContent(song.content, preference: preference, degrees: degrees)
        if lyricsOnly { shown = shown.lyricsOnly }
        let info = [display.displayedKey.map { "Tom: \($0)" }, song.effectivePlayCapo > 0 ? "Capo \(song.effectivePlayCapo)ª" : nil]
            .compactMap { $0 }.joined(separator: " · ")

        return VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.title3.bold()).lineLimit(2)
                    Text([song.artist, info].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Abrir", systemImage: "book", action: onOpen).buttonStyle(.borderedProminent)
                Button("Fechar prévia", systemImage: "xmark", action: onClose)
                    .labelStyle(.iconOnly).buttonStyle(.bordered)
            }
            .padding()
            Divider()
            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 12) {
                    if !song.notes.isEmpty { Text(song.notes).italic().foregroundStyle(.area) }
                    ChordSheetView(content: shown, fontSize: fontSize, columns: 1)
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(song.id)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
