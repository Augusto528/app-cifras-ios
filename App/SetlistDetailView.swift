import CifrasCore
import SwiftUI

/// Detalhe do repertório (4.6): cabeçalho com data, ensaios e Tocar; itens em cartões, reordenados pela alça.
struct SetlistDetailView: View {
    let setlistId: String
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var route: ViewerRoute?
    @State private var sheet: Sheet?
    @State private var renaming = false
    @State private var name = ""
    @State private var confirmDelete = false
    @State private var error: String?
    @AppStorage(Prefs.accidental) private var accidental = AccidentalPreference.auto

    enum Sheet: Identifiable {
        case add, date, export
        case item(Int), versions(Int, String), separator(index: Int, new: Bool), rehearsal(String?), share(URL)
        var id: String { "\(self)" }
    }

    private var setlist: SetlistData? { library.data.setlist(setlistId) }

    var body: some View {
        if let setlist {
            let entries = setlist.entries(in: library.data)
            List {
                header(setlist, setlist.summary(in: library.data)).plainRow().moveDisabled(true)
                ForEach(entries) { e in row(e, number: number(of: e, in: entries)).plainRow() }
                    .onMove { from, to in move(entries, from, to) }
                HStack {
                    Button("Adicionar música", systemImage: "plus") { sheet = .add }
                    Button("Separador", systemImage: "rectangle.split.1x2") { sheet = .separator(index: setlist.items.count, new: true) }
                }
                .buttonStyle(.bordered).plainRow().moveDisabled(true)
            }
            .listStyle(.plain)
            // Sempre em edição: é o que mostra a alça de arrastar do sistema em cada item.
            .environment(\.editMode, .constant(.active))
            .frame(maxWidth: 900).frame(maxWidth: .infinity)
            .navigationTitle(setlist.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Adicionar músicas", systemImage: "plus") { sheet = .add }
                    Button("Compartilhar", systemImage: "square.and.arrow.up") {
                        do { sheet = .share(try library.shareSetlist(setlistId)) } catch { self.error = error.localizedDescription }
                    }
                    Button("Exportar PDF", systemImage: "arrow.down.doc") { sheet = .export }
                    Menu("Mais", systemImage: "ellipsis.circle") {
                        Button("Renomear", systemImage: "pencil") { name = setlist.name; renaming = true }
                        Button("Excluir repertório", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationDestination(item: $route) { SongViewerView(route: $0) }
            .sheet(item: $sheet) { content($0, setlist) }
            .alert("Renomear", isPresented: $renaming) {
                TextField("Nome", text: $name)
                Button("Salvar") {
                    let n = name.trimmingCharacters(in: .whitespaces)
                    if !n.isEmpty { edit { $0.name = n } }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("Excluir \"\(setlist.name)\"?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) {
                    try? library.update { $0.setlists.removeAll { $0.id == setlistId } }
                    dismiss()
                }
            } message: { Text("Os ensaios dele também saem do calendário. As músicas continuam na biblioteca.") }
            .alert("Cifras", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        } else {
            ContentUnavailableView("Repertório não encontrado", systemImage: "list.bullet.rectangle")
        }
    }

    @ViewBuilder private func content(_ which: Sheet, _ setlist: SetlistData) -> some View {
        switch which {
        case .add: ItemPickerSheet(target: .setlist(setlistId))
        case .date: DateSheet(setlistId: setlistId)
        case .export:
            ExportSheet(fileName: setlist.name, hasScores: library.data.hasScores(setlist: setlistId)) { [data = library.data, accidental] lyrics, scores in
                data.exportParts(setlist: setlistId, lyricsOnly: lyrics, includeScores: scores, preference: accidental)
            }
        case .item(let i): ItemSettingsSheet(setlistId: setlistId, itemIndex: i)
        case .versions(let i, let songId):
            VersionsSheet(songId: songId, inSetlist: true) { picked in
                try? library.update { $0.chooseVersion(setlist: setlistId, item: i, songId: picked, now: LibraryModel.nowMs) }
            }
        case .separator(let i, let new): SeparatorSheet(setlistId: setlistId, index: i, new: new)
        case .rehearsal(let id): RehearsalSheet(rehearsalId: id, day: suggestedRehearsal(setlist), fixedSetlist: setlistId)
        case .share(let url): ShareSheet(url: url)
        }
    }

    /// Véspera do evento, ou hoje.
    private func suggestedRehearsal(_ s: SetlistData) -> Int64 { max((s.eventDate ?? 0) - 1, EpochDay.today) }

    private func header(_ data: SetlistData, _ s: Setlist) -> some View {
        let today = EpochDay.today
        let coming = data.rehearsals.filter { $0.day >= today }.sorted { $0.day < $1.day }
        let facts = [s.eventDate.flatMap { SetlistGroups.countdown($0, today: today) }, s.songCount == 1 ? "1 música" : "\(s.songCount) músicas",
                     SetlistGroups.duration(s.totalSeconds).map { "≈ " + $0 + (s.untimed > 0 ? " + \(s.untimed) sem duração" : "") }]
        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Button { sheet = .date } label: {
                    Text(s.eventDate.map(EpochDay.label) ?? "Definir data").font(.title.bold()).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                Text(facts.compactMap { $0 }.joined(separator: " · "))
                FlowLayout(spacing: 8) {
                    ForEach(coming) { r in
                        chip((["Ensaio", EpochDay.label(r.day), r.title]).filter { !$0.isEmpty }.joined(separator: " · "), "music.mic") { sheet = .rehearsal(r.id) }
                    }
                    chip("Marcar ensaio", "calendar.badge.plus") { sheet = .rehearsal(nil) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { play() } label: { Label("Tocar", systemImage: "play.fill").font(.title3.bold()).padding(.horizontal, 24).frame(height: 60) }
                .buttonStyle(.plain).foregroundStyle(.background).background(.area, in: Capsule())
                .disabled(s.songCount == 0).opacity(s.songCount == 0 ? 0.4 : 1)
        }
        .padding(20)
        .foregroundStyle(.onAreaContainer)
        .background(AreaGradient(), in: RoundedRectangle(cornerRadius: 24))
    }

    private func chip(_ text: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // Sem Label: dentro de lista ele reserva a coluna do ícone e esmaga o texto.
            HStack(spacing: 6) { Image(systemName: icon); Text(text).multilineTextAlignment(.leading) }.font(.subheadline).padding(.horizontal, 12).frame(minHeight: 36)
                .background(.background.opacity(0.5), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func row(_ e: SetlistEntry, number: Int?) -> some View {
        let index = Int(e.entryId)
        if e.isSeparator {
            let color = e.color.map { AnyShapeStyle(Color(argb: $0)) } ?? AnyShapeStyle(.area)
            HStack {
                Button { sheet = .separator(index: index, new: false) } label: {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 3).frame(width: 6, height: 28)
                        Text(e.title.uppercased()).font(.headline)
                    }
                    .foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button("Tirar separador", systemImage: "xmark") { remove(index) }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).frame(width: 36, height: 44)
            }
            .padding(.top, 8)
        } else {
            HStack(spacing: 12) {
                Button { play(from: e.entryId) } label: {
                    HStack(spacing: 12) {
                        Text(number.map(String.init) ?? "").font(.headline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.title).font(.headline)
                            let info = details(e)
                            if !info.isEmpty { Text(info).font(.subheadline).foregroundStyle(.secondary) }
                            if let note = e.note, !note.isEmpty { Text(note).font(.subheadline).italic().foregroundStyle(.area) }
                        }
                        Spacer(minLength: 0)
                        KeyBadge(text: e.isScore ? "PDF" : keyLabel(e) ?? "–", muted: e.isScore || keyLabel(e) == nil)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Menu { itemMenu(e, index) } label: { Image(systemName: "ellipsis").frame(width: 32, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("Opções de \(e.title)")
            }
            .padding(12)
            .cardBackground()
        }
    }

    @ViewBuilder private func itemMenu(_ e: SetlistEntry, _ index: Int) -> some View {
        if let songId = e.songId {
            Button("Tom, capo e nota deste repertório", systemImage: "slider.horizontal.3") { sheet = .item(index) }
            if library.data.versions(of: songId).count > 1 {
                Button("Trocar a versão", systemImage: "square.on.square") { sheet = .versions(index, songId) }
            }
        } else {
            Button(e.note == nil ? "Escrever nota" : "Editar nota", systemImage: "note.text") { sheet = .item(index) }
        }
        Button("Separador antes deste", systemImage: "rectangle.split.1x2") { sheet = .separator(index: index, new: true) }
        Button("Tirar do repertório", systemImage: "minus.circle", role: .destructive) { remove(index) }
    }

    private func details(_ e: SetlistEntry) -> String {
        [e.isScore ? "Partitura" : "", e.artist, e.songId.flatMap(library.song)?.versionName.map { "versão: \($0)" } ?? "",
         e.transposeSteps != nil ? "tom só deste repertório" : "", (e.playCapo ?? 0) > 0 ? "capo \(e.playCapo!)ª" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func number(of e: SetlistEntry, in all: [SetlistEntry]) -> Int? {
        guard !e.isSeparator else { return nil }
        return all.prefix(while: { $0.entryId != e.entryId }).filter { !$0.isSeparator }.count + 1
    }

    private func keyLabel(_ e: SetlistEntry) -> String? {
        guard let key = e.originalKey, !e.isSeparator else { return nil }
        return Transposer.transposeKey(key, steps: e.playedSteps, preference: accidental) ?? key
    }

    // MARK: Ações

    private func play(from entryId: Int64? = nil) {
        let q = library.data.playQueue(setlist: setlistId)
        guard !q.songIds.isEmpty else { return }
        let start = entryId.flatMap { id in q.itemIndexes.firstIndex(of: Int(id)) } ?? 0
        route = ViewerRoute(songIds: q.songIds, index: start, setlistId: setlistId, itemIndexes: q.itemIndexes)
    }

    private func edit(_ change: (inout SetlistData) -> Void) {
        try? library.update { $0.updateSetlist(setlistId, now: LibraryModel.nowMs, change) }
    }

    private func remove(_ index: Int) {
        edit { if $0.items.indices.contains(index) { $0.items.remove(at: index) } }
    }

    private func move(_ entries: [SetlistEntry], _ from: IndexSet, _ to: Int) {
        let source = IndexSet(from.map { Int(entries[$0].entryId) })
        let destination = to < entries.count ? Int(entries[to].entryId) : (setlist?.items.count ?? 0)
        edit { $0.items.move(fromOffsets: source, toOffset: destination) }
    }
}

private extension View {
    /// Linha de lista sem fundo nem divisória, para os cartões.
    func plainRow() -> some View {
        listRowSeparator(.hidden).listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }
}

/// Separador do repertório: título com sugestões e cor.
struct SeparatorSheet: View {
    let setlistId: String
    let index: Int
    let new: Bool
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var color: Int64?

    private static let suggestions = ["Abertura", "Louvor", "Adoração", "Ofertório", "Comunhão", "Intervalo", "Bis", "Encerramento"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ex.: Louvor, Intervalo", text: $title)
                FlowLayout(spacing: 8) {
                    ForEach(Self.suggestions, id: \.self) { s in Pill(title: s, on: title == s) { title = s } }
                }
                Picker("Cor", selection: $color) {
                    Text("Padrão").tag(Int64?.none)
                    ForEach(FolderStrip.colors, id: \.1) { Text($0.0).tag(Int64?.some($0.1)) }
                }
            }
            .navigationTitle(new ? "Novo separador" : "Separador")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar", action: save).disabled(!title.isNotBlankUI) }
            }
            .onAppear {
                guard !new, let item = library.data.setlist(setlistId)?.items[safe: index], case .separator(let t) = item.kind else { return }
                title = t; color = item.color
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let kind = SetlistItem.Kind.separator(title.trimmingCharacters(in: .whitespaces))
        try? library.update { d in
            d.updateSetlist(setlistId, now: LibraryModel.nowMs) { s in
                if new { s.items.insert(SetlistItem(kind, color: color), at: min(index, s.items.count)) }
                else if s.items.indices.contains(index) { s.items[index].kind = kind; s.items[index].color = color }
            }
        }
        dismiss()
    }
}

/// Tom, capo e nota só deste item do repertório. "Usar os da música" apaga os ajustes.
struct ItemSettingsSheet: View {
    let setlistId: String
    let itemIndex: Int
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var steps = 0
    @State private var capo = 0
    @State private var custom = false
    @State private var note = ""
    @State private var loaded = false

    private var isScore: Bool { if case .score = library.data.setlist(setlistId)?.items[safe: itemIndex]?.kind { true } else { false } }

    var body: some View {
        NavigationStack {
            Form {
                if !isScore { Section {
                    Toggle("Tom e capo só neste repertório", isOn: $custom)
                    if custom {
                        Stepper("Tom: \(steps > 0 ? "+" : "")\(steps) semitons", value: $steps, in: -6...6)
                        Stepper("Capo: \(capo == 0 ? "sem" : "\(capo)ª casa")", value: $capo, in: 0...12)
                    }
                } footer: { Text("Desligado, vale o tom e o capo salvos na música.") } }
                Section("Nota do item") {
                    TextField("Ex.: entrar só no refrão", text: $note, axis: .vertical)
                        .onChange(of: note) { _, v in if v.count > 200 { note = String(v.prefix(200)) } }
                }
            }
            .navigationTitle("Neste repertório")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar", action: save) }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.medium])
    }

    private func load() {
        guard !loaded, let item = library.data.setlist(setlistId)?.items[safe: itemIndex] else { return }
        loaded = true
        custom = item.transposeSteps != nil || item.playCapo != nil
        // Sem ajuste próprio, parte do que a música usa: salvar só uma nota não pode mudar o tom.
        var song: Song?
        if case .song(let id) = item.kind { song = library.song(id) }
        steps = item.transposeSteps ?? song?.transposeSteps ?? 0
        capo = item.playCapo ?? song?.effectivePlayCapo ?? 0
        note = item.note ?? ""
    }

    private func save() {
        try? library.update { d in
            d.updateSetlist(setlistId, now: LibraryModel.nowMs) { s in
                guard s.items.indices.contains(itemIndex) else { return }
                s.items[itemIndex].transposeSteps = custom ? steps : nil
                s.items[itemIndex].playCapo = custom ? capo : nil
                s.items[itemIndex].note = note.isNotBlankUI ? note : nil
            }
        }
        dismiss()
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Adicionar músicas e partituras a um repertório ou a uma pasta: cartões que marcam e desmarcam.
struct ItemPickerSheet: View {
    enum Target { case setlist(String), folder(String) }

    let target: Target
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var folder: String?
    /// Marcados, na ordem em que foram tocados (partituras como `score:<id>`).
    @State private var chosen: [String] = []
    @State private var asking = false
    @State private var showScores = false

    private struct Item: Identifiable { let id: String; let title: String; let artist: String; let key: String? }

    private var tree: FolderTree { FolderTree(library.data.folders) }
    private var links: FolderLinks { library.data.folderLinks }

    private var songs: [Item] {
        var f = LibraryFilters(); f.query = query
        var list = LibrarySearch.filter(LibrarySearch.inFolder(library.summaries, members: nil, f), f)
        if let folder { let m = links.songsUnder(tree, folder); list = LibrarySearch.filter(library.summaries, f).filter { m.contains($0.id) } }
        return list.map { Item(id: $0.id, title: $0.title, artist: $0.artist, key: $0.originalKey) }
    }

    private var scores: [Item] {
        let q = TextNormalizer.normalize(query)
        let m = folder.map { links.scoresUnder(tree, $0) }
        return LibrarySearch.filterScores(library.data.scores, LibraryFilters())
            .filter { (m?.contains($0.id) ?? true) && (q.isEmpty || TextNormalizer.normalize($0.title + " " + $0.artist).contains(q)) }
            .map { Item(id: QueueId.score($0.id), title: $0.title, artist: $0.artist, key: nil) }
    }

    /// O que já está no destino.
    private var present: Set<String> {
        switch target {
        case .setlist(let id): Set(library.data.playQueue(setlist: id).songIds)
        case .folder(let id): links.songsIn(id).union(links.scoresIn(id).map(QueueId.score))
        }
    }

    var body: some View {
        let songs = songs, scores = scores, present = present
        let items = showScores ? scores : songs
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Tipo", selection: $showScores) {
                        Text("Cifras (\(songs.count))").tag(false)
                        Text("Partituras (\(scores.count))").tag(true)
                    }
                    .pickerStyle(.segmented)
                    folders(items)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 10)], spacing: 10) {
                        ForEach(items) { card($0, inTarget: present.contains($0.id)) }
                    }
                    if items.isEmpty { Text("Nada encontrado.").foregroundStyle(.secondary) }
                }
                .padding()
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pesquisar")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Text(chosen.count == 1 ? "1 escolhida" : "\(chosen.count) escolhidas")
                    Spacer()
                    Button("Adicionar (\(chosen.count))", action: add).buttonStyle(.borderedProminent).controlSize(.large).disabled(chosen.isEmpty)
                }
                .padding().background(.bar)
            }
            .alreadyThereDialog(isPresented: $asking, many: chosen.count > 1) { commit(onlyMissing: $0) }
        }
        .presentationSizing(.page)
    }

    private var title: String { if case .folder = target { "Adicionar à pasta" } else { "Adicionar ao repertório" } }

    @ViewBuilder private func folders(_ items: [Item]) -> some View {
        if !library.data.folders.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Pill(title: "Todas", on: folder == nil) { folder = nil }
                    ForEach(tree.flattened()) { f in
                        Pill(title: f.name, color: f.color.map(Color.init(argb:)) ?? Palette.orange, on: folder == f.id) { folder = f.id }
                    }
                }
            }
        }
        if folder != nil, !items.isEmpty {
            Button("Adicionar a pasta inteira (\(items.count))", systemImage: "folder.badge.plus") {
                chosen += items.map(\.id).filter { !chosen.contains($0) }
            }
        }
    }

    private func card(_ i: Item, inTarget: Bool) -> some View {
        let on = chosen.contains(i.id)
        return Button { if on { chosen.removeAll { $0 == i.id } } else { chosen.append(i.id) } } label: {
            HStack(spacing: 12) {
                KeyBadge(text: showScores ? "PDF" : i.key ?? "–", muted: i.key == nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.title).font(.headline).lineLimit(2)
                    if !i.artist.isEmpty { Text(i.artist).font(.subheadline).foregroundStyle(.secondary) }
                    if inTarget {
                        Text(title == "Adicionar à pasta" ? "Já está na pasta" : "Já está no repertório").font(.caption).foregroundStyle(.area)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.area) }
            }
            .padding(12).cardBackground(highlighted: on)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func add() {
        if case .setlist(let id) = target, !library.data.alreadyInSetlist(id, songIds: chosen).isEmpty { asking = true } else { commit(onlyMissing: false) }
    }

    private func commit(onlyMissing: Bool) {
        try? library.update { d in
            switch target {
            case .setlist(let id): d.addToSetlist(id, songIds: chosen, onlyMissing: onlyMissing, now: LibraryModel.nowMs)
            case .folder(let id):
                d.addSongs(Set(chosen.filter { QueueId.scoreId($0) == nil }), toFolder: id)
                d.addScores(Set(chosen.compactMap(QueueId.scoreId)), toFolder: id)
            }
        }
        dismiss()
    }
}

private extension View {
    /// "Já está no repertório": colocar de novo ou só as que faltam (`true`).
    func alreadyThereDialog(isPresented: Binding<Bool>, many: Bool, commit: @escaping (Bool) -> Void) -> some View {
        alert("Já está no repertório", isPresented: isPresented) {
            Button(many ? "Colocar todas, repetindo" : "Colocar de novo") { commit(false) }
            if many { Button("Só as que faltam") { commit(true) } }
            Button("Cancelar", role: .cancel) {}
        }
    }
}

/// "Adicionar ao repertório" a partir de uma ou mais músicas: só os repertórios de hoje em diante e os sem data.
struct AddToSetlistSheet: View {
    let ids: [String]
    var onDone: () -> Void = {}
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var asking: String?

    var body: some View {
        let active = SetlistGroups.active(library.data.setlists.map { $0.summary(in: library.data) }, today: EpochDay.today)
        NavigationStack {
            List {
                Section("Repertórios") {
                    ForEach(active) { s in
                        Button { choose(s.id) } label: {
                            VStack(alignment: .leading) {
                                Text(s.name).font(.headline)
                                Text(s.eventDate.map(EpochDay.label) ?? "Sem data").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                    if active.isEmpty { Text("Nenhum repertório de hoje em diante.").foregroundStyle(.secondary) }
                }
                Section("Novo repertório") {
                    HStack {
                        TextField("Nome", text: $newName)
                        Button("Criar e adicionar", action: create).disabled(!newName.isNotBlankUI)
                    }
                }
            }
            .navigationTitle("Adicionar ao repertório")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .alreadyThereDialog(isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), many: ids.count > 1) { [asking] in
                commit(asking, onlyMissing: $0)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func choose(_ id: String) {
        if library.data.alreadyInSetlist(id, songIds: ids).isEmpty { commit(id, onlyMissing: false) } else { asking = id }
    }

    private func commit(_ id: String?, onlyMissing: Bool) {
        guard let id else { return }
        try? library.update { $0.addToSetlist(id, songIds: ids, onlyMissing: onlyMissing, now: LibraryModel.nowMs) }
        onDone(); dismiss()
    }

    private func create() {
        let setlist = SetlistData(name: newName.trimmingCharacters(in: .whitespaces), createdAt: LibraryModel.nowMs, updatedAt: LibraryModel.nowMs)
        try? library.update { $0.setlists.append(setlist) }
        commit(setlist.id, onlyMissing: false)
    }
}
