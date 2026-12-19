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

/// Biblioteca ("Cifras", 4.2): busca, filtros, pastas, separadores, versões e seleção múltipla.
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
    @State private var quick: Quick?
    @State private var error: String?
    @AppStorage(Prefs.libraryPreview) private var previewOn = true
    @State private var previewId: String?
    @State private var width: CGFloat = 0

    enum Quick { case recent, mostPlayed }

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

    private var summaries: [SongSummary] { library.data.songs.map(\.summary) }
    private var tree: FolderTree { FolderTree(library.data.folders) }

    /// Tela larga (≥ 600 pt, como no Android) com a opção ligada: tocar mostra a prévia ao lado.
    private var split: Bool { previewOn && width >= 600 }
    private var previewed: Song? { split ? previewId.flatMap(library.song) : nil }

    private var visible: [SongSummary] {
        let members = folderId.map { library.data.folderLinks.songsIn($0) }
        return LibrarySearch.filter(LibrarySearch.inFolder(summaries, members: members, filters), filters)
    }

    var body: some View {
        NavigationStack {
            let list = visible
            let versions = LibrarySearch.versionCounts(summaries)
            HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    breadcrumb
                    upcomingPill
                    quickRow
                    if list.isEmpty {
                        empty
                    } else if filters.query.isNotBlankUI || filters.isActive || library.data.groups.isEmpty {
                        grid(list, versions: versions)
                    } else {
                        ForEach(Array(LibrarySearch.sections(list, groups: library.data.groups).enumerated()), id: \.offset) { _, section in
                            groupHeader(section.group)
                            if section.group?.collapsed != true { grid(section.songs, versions: versions) }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 90)
            }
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
            .safeAreaInset(edge: .bottom) { folderBar }
            .navigationDestination(item: $route) { SongViewerView(route: $0) }
            .sheet(item: $editing) { SongEditorView(original: $0) }
            .sheet(isPresented: $creating) { SongEditorView(original: nil, folderId: folderId) }
            .sheet(item: Binding(get: { addToSetlist.map { SongIds(ids: $0) } }, set: { addToSetlist = $0?.ids })) { target in
                AddToSetlistSheet(ids: target.ids) { selecting = false; selection = [] }
            }
            .sheet(isPresented: $importing) { ImportView(folderId: folderId) }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showStage) { StageSyncSheet() }
            .sheet(isPresented: $showGroups) { GroupsView() }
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
                Button("Filtrar", systemImage: filters.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
                    showFilters = true
                }
                .popover(isPresented: $showFilters) { filterPanel }
                Button("Palco sincronizado", systemImage: StageSync.shared.role == .leading ? "wifi.circle.fill" : "wifi") { showStage = true }
                Button("Configurações", systemImage: "gearshape") { showSettings = true }
                Menu("Adicionar", systemImage: "plus") {
                    Button("Adicionar música", systemImage: "music.note") { creating = true }
                    Button("Importar música", systemImage: "square.and.arrow.down") { importing = true }
                    Button("Nova pasta", systemImage: "folder.badge.plus") { promptFolder(renaming: nil) }
                    Button("Separadores", systemImage: "rectangle.3.group") { showGroups = true }
                }
                if let folderId {
                    Button("Tocar a pasta", systemImage: "play.fill") {
                        let ids = visible.map(\.id)
                        if !ids.isEmpty { route = ViewerRoute(songIds: ids) }
                    }
                    Menu("Pasta", systemImage: "folder") {
                        Button("Renomear") { promptFolder(renaming: folderId) }
                        Button("Nova subpasta") { promptFolder(renaming: nil, parent: folderId) }
                        Button("Excluir pasta", role: .destructive) {
                            run { try library.update { $0.deleteFolder(folderId) } }
                            self.folderId = tree[folderId]?.parentId
                        }
                    }
                }
            }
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
        Menu("Separador") {
            ForEach(library.data.groups) { g in
                Button(g.name) { run { try library.update { $0.setGroup(selection, groupId: g.id) } } }
            }
            Button("Nenhum") { run { try library.update { $0.setGroup(selection, groupId: nil) } } }
        }
        if let folderId {
            Button("Tirar desta pasta") { run { try library.update { $0.removeSongs(selection, fromFolder: folderId) } } }
        }
        Button("Excluir", role: .destructive) { deleting = selection }
    }

    private var breadcrumb: some View {
        let path = tree.path(folderId)
        return HStack(spacing: 6) {
            Button("Início") { folderId = nil }
            ForEach(path) { f in
                Text("›").foregroundStyle(.secondary)
                Button(f.name) { folderId = f.id }
            }
            Spacer()
        }
        .font(.subheadline)
        .opacity(path.isEmpty ? 0.6 : 1)
    }

    /// Eventos de hoje até daqui a 3 dias: toque para tocar o repertório.
    @ViewBuilder private var upcomingPill: some View {
        let today = EpochDay.today
        let upcoming = LibrarySearch.upcomingEvents(library.data.setlists.map { $0.summary(in: library.data) }, today: today)
        if let next = upcoming.first, let day = next.eventDate {
            Button {
                let q = library.data.playQueue(setlist: next.id)
                if !q.songIds.isEmpty { route = ViewerRoute(songIds: q.songIds, setlistId: next.id, itemIndexes: q.itemIndexes) }
            } label: {
                Label("\(next.name) · \(day == today ? "hoje" : day == today + 1 ? "amanhã" : "em \(day - today) dias")",
                      systemImage: "calendar.badge.clock")
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Palette.orange.opacity(0.18), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var quickRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                chip("Recentes", "clock", .recent)
                chip("Mais tocadas", "flame", .mostPlayed)
                if filters.isActive {
                    Text("\(visible.count) de \(summaries.count)").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let quick {
                let songs = quick == .recent ? LibrarySearch.recent(summaries) : LibrarySearch.mostPlayed(summaries)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(songs) { s in
                            Button { open(s.id, in: songs.map(\.id)) } label: {
                                Text(s.title + (quick == .mostPlayed ? " · \(s.playCount)×" : s.originalKey.map { " · \($0)" } ?? ""))
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(.thinMaterial, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        if songs.isEmpty { Text("Nada por aqui ainda.").foregroundStyle(.secondary) }
                    }
                }
            }
        }
    }

    private func chip(_ title: String, _ icon: String, _ kind: Quick) -> some View {
        Button { quick = quick == kind ? nil : kind } label: {
            Label(title, systemImage: icon)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(quick == kind ? Palette.orange.opacity(0.2) : Color.secondary.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func groupHeader(_ group: LibraryGroup?) -> some View {
        Group {
            if let group {
                Button {
                    run { try library.update { d in
                        if let i = d.groups.firstIndex(where: { $0.id == group.id }) { d.groups[i].collapsed.toggle() }
                    } }
                } label: {
                    HStack {
                        Image(systemName: group.collapsed ? "chevron.right" : "chevron.down")
                        Text(group.name).bold()
                        Spacer()
                    }
                    .foregroundStyle(Palette.orange)
                }
                .buttonStyle(.plain)
            } else {
                Divider().frame(width: 40)
            }
        }
        .padding(.top, 8)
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
        let selected = selection.contains(s.id) || (!selecting && previewed?.id == s.id)
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(s.title).font(.headline).lineLimit(2)
                    ForEach(Array(folderColors.enumerated()), id: \.offset) { _, c in Circle().fill(c).frame(width: 8, height: 8) }
                }
                Text(s.artist.isEmpty ? "Artista não informado" : s.artist).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    if let versions { Text("\(versions) versões").font(.caption).padding(.horizontal, 6).background(.thinMaterial, in: Capsule()) }
                    else if let name = s.versionName { Text(name).font(.caption) }
                    if let bpm = s.bpm { Text("♩ \(bpm)").font(.caption).foregroundStyle(.secondary) }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                HStack {
                    Button { toggleFavorite(s) } label: { Image(systemName: s.isFavorite ? "star.fill" : "star").foregroundStyle(s.isFavorite ? .yellow : .secondary) }
                        .buttonStyle(.plain)
                    cardMenu(s)
                }
                if let key = s.originalKey { Text(key).font(.callout.bold()).padding(.horizontal, 10).padding(.vertical, 2).background(Palette.orange.opacity(0.15), in: Capsule()) }
            }
        }
        .padding(12)
        .background(selected ? Palette.orange.opacity(0.18) : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? Palette.orange : .clear, lineWidth: 2))
        .contentShape(RoundedRectangle(cornerRadius: 14))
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
            Menu("Adicionar à pasta", systemImage: "folder") {
                ForEach(tree.flattened()) { f in
                    Button(f.name) { run { try library.update { $0.addSongs([s.id], toFolder: f.id) } } }
                }
            }
            Button("Adicionar ao repertório", systemImage: "list.bullet.rectangle") { addToSetlist = [s.id] }
            Menu("Separador na tela inicial", systemImage: "rectangle.3.group") {
                ForEach(library.data.groups) { g in Button(g.name) { run { try library.update { $0.setGroup([s.id], groupId: g.id) } } } }
                Button("Nenhum") { run { try library.update { $0.setGroup([s.id], groupId: nil) } } }
            }
            if let folderId {
                Button("Tirar desta pasta", systemImage: "folder.badge.minus") {
                    run { try library.update { $0.removeSongs([s.id], fromFolder: folderId) } }
                }
            }
            Button("Excluir", systemImage: "trash", role: .destructive) { deleting = [s.id] }
        } label: {
            Image(systemName: "ellipsis").padding(6).contentShape(Rectangle())
        }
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

    private var folderBar: some View {
        let folders = tree.children(folderId)
        return Group {
            if !folders.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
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
                            .contextMenu {
                                Button("Renomear") { promptFolder(renaming: f.id) }
                                ColorPicker("Cor", selection: Binding(
                                    get: { f.color.map(Color.init(argb:)) ?? Palette.orange },
                                    set: { c in run { try library.update { d in
                                        if let i = d.folders.firstIndex(where: { $0.id == f.id }) { d.folders[i].color = c.argb }
                                    } } }))
                                Button("Excluir pasta", role: .destructive) { run { try library.update { $0.deleteFolder(f.id) } } }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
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
                    Text([song.artist.isEmpty ? "Artista não informado" : song.artist, info].filter { !$0.isEmpty }.joined(separator: " · "))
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
                    if !song.notes.isEmpty { Text(song.notes).italic().foregroundStyle(Palette.orange) }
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

/// Separadores da tela inicial: criar, renomear, reordenar e apagar.
struct GroupsView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""

    private var sorted: [LibraryGroup] { library.data.groups.sorted { $0.position < $1.position } }

    var body: some View {
        NavigationStack {
            List {
                existing
                creator
            }
            .navigationTitle("Separadores")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Pronto") { dismiss() } }
                ToolbarItem(placement: .cancellationAction) { EditButton() }
            }
        }
    }

    private var existing: some View {
        Section {
            ForEach(sorted) { g in
                TextField("Nome", text: nameBinding(g))
            }
            .onDelete(perform: remove)
            .onMove(perform: move)
        } footer: {
            Text("As músicas continuam na biblioteca ao apagar um separador.")
        }
    }

    private var creator: some View {
        Section("Novo separador") {
            HStack {
                TextField("Ex.: Louvor, Natal", text: $newName)
                Button("Criar", action: create)
            }
        }
    }

    private func nameBinding(_ g: LibraryGroup) -> Binding<String> {
        Binding(
            get: { g.name },
            set: { value in
                try? library.update { d in
                    if let i = d.groups.firstIndex(where: { $0.id == g.id }) { d.groups[i].name = value }
                }
            }
        )
    }

    private func remove(_ offsets: IndexSet) {
        let ids = offsets.map { sorted[$0].id }
        try? library.update { d in for id in ids { d.deleteGroup(id) } }
    }

    private func move(_ from: IndexSet, _ to: Int) {
        var list = sorted
        list.move(fromOffsets: from, toOffset: to)
        try? library.update { d in
            for (position, g) in list.enumerated() {
                if let j = d.groups.firstIndex(where: { $0.id == g.id }) { d.groups[j].position = position }
            }
        }
    }

    private func create() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        try? library.update { d in
            d.groups.append(LibraryGroup(id: UUID().uuidString, name: name, position: d.groups.count))
        }
        newName = ""
    }
}
