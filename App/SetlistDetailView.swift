import CifrasCore
import SwiftUI

/// Detalhe do repertório (4.6): resumo, tons, itens com ajustes só deste repertório e tocar em sequência.
struct SetlistDetailView: View {
    let setlistId: String
    @Environment(LibraryModel.self) private var library
    @State private var route: ViewerRoute?
    @State private var adding = false
    @State private var separatorPrompt = false
    @State private var separatorTitle = ""
    @State private var itemSettings: ItemTarget?
    @State private var showDate = false

    struct ItemTarget: Identifiable { let id: Int }

    private var setlist: SetlistData? { library.data.setlist(setlistId) }

    var body: some View {
        if let setlist {
            let entries = setlist.entries(in: library.data)
            let summary = setlist.summary(in: library.data)
            List {
                Section { header(summary, entries) }
                Section {
                    ForEach(entries) { e in row(e, number: number(of: e, in: entries)) }
                        .onDelete { offsets in remove(offsets.map { entries[$0].entryId }) }
                        .onMove { from, to in move(entries, from, to) }
                    if entries.isEmpty { Text("Nada aqui ainda. Toque em Adicionar.").foregroundStyle(.secondary) }
                }
            }
            .navigationTitle(setlist.name)
            .toolbar { ToolbarItem(placement: .primaryAction) { EditButton() } }
            .navigationDestination(item: $route) { SongViewerView(route: $0) }
            .sheet(isPresented: $adding) { SongPickerSheet(setlistId: setlistId) }
            .sheet(isPresented: $showDate) { DateSheet(setlistId: setlistId) }
            .sheet(item: $itemSettings) { ItemSettingsSheet(setlistId: setlistId, itemIndex: $0.id) }
            .alert("Novo separador", isPresented: $separatorPrompt) {
                TextField("Ex.: Louvor, Intervalo", text: $separatorTitle)
                Button("Adicionar") { addSeparator() }
                Button("Cancelar", role: .cancel) {}
            }
        } else {
            ContentUnavailableView("Repertório não encontrado", systemImage: "list.bullet.rectangle")
        }
    }

    private func header(_ s: Setlist, _ entries: [SetlistEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Button { showDate = true } label: {
                    Label(s.eventDate.map(EpochDay.label) ?? "Definir data", systemImage: "calendar")
                }
                .buttonStyle(.bordered)
                Text("\(s.songCount) item(ns)")
                if let t = SetlistGroups.duration(s.totalSeconds) { Text(t + (s.untimed > 0 ? "+" : "")) }
            }
            let keys = entries.compactMap { keyLabel($0) }
            if !keys.isEmpty {
                Text("Tons: " + keys.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("Tocar em sequência", systemImage: "play.fill") { play() }.buttonStyle(.borderedProminent)
                Button("Adicionar", systemImage: "plus") { adding = true }.buttonStyle(.bordered)
                Button("Separador", systemImage: "rectangle.split.1x2") { separatorTitle = ""; separatorPrompt = true }.buttonStyle(.bordered)
            }
        }
    }

    private func row(_ e: SetlistEntry, number: Int?) -> some View {
        Button {
            if !e.isSeparator { play(from: e.entryId) }
        } label: {
            if e.isSeparator {
                Text(e.title).font(.headline).foregroundStyle(e.color.map(Color.init(argb:)) ?? Palette.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .top) {
                    Text(number.map(String.init) ?? "").font(.headline.monospacedDigit()).frame(width: 28, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(e.title).font(.headline)
                            if e.scoreId != nil { Image(systemName: "doc.richtext").foregroundStyle(.secondary) }
                        }
                        if !e.artist.isEmpty { Text(e.artist).font(.subheadline).foregroundStyle(.secondary) }
                        if let note = e.note, !note.isEmpty {
                            Text(note).font(.caption).padding(.horizontal, 6).background(Palette.orange.opacity(0.15), in: Capsule())
                        }
                    }
                    Spacer()
                    if let k = keyLabel(e) {
                        Text(k + (e.playCapo.map { " · capo \($0)" } ?? ""))
                            .font(.callout.bold()).foregroundStyle(e.hasOverride ? Palette.orange : .primary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            if e.songId != nil { Button("Tom, capo e nota deste repertório", systemImage: "slider.horizontal.3") { itemSettings = ItemTarget(id: Int(e.entryId)) } }
            Button("Tirar do repertório", systemImage: "minus.circle", role: .destructive) { remove([e.entryId]) }
        }
    }

    private func number(of e: SetlistEntry, in all: [SetlistEntry]) -> Int? {
        guard !e.isSeparator else { return nil }
        return all.prefix(while: { $0.entryId != e.entryId }).filter { !$0.isSeparator }.count + 1
    }

    private func keyLabel(_ e: SetlistEntry) -> String? {
        guard let key = e.originalKey, !e.isSeparator else { return nil }
        return Transposer.transposeKey(key, steps: e.playedSteps, preference: .auto) ?? key
    }

    // MARK: Ações

    private func play(from entryId: Int64? = nil) {
        let q = library.data.playQueue(setlist: setlistId)
        guard !q.songIds.isEmpty else { return }
        let start = entryId.flatMap { id in q.itemIndexes.firstIndex(of: Int(id)) } ?? 0
        route = ViewerRoute(songIds: q.songIds, index: start, setlistId: setlistId, itemIndexes: q.itemIndexes)
    }

    private func remove(_ ids: [Int64]) {
        let drop = Set(ids.map(Int.init))
        try? library.update { d in
            d.updateSetlist(setlistId, now: LibraryModel.nowMs) { s in
                s.items = s.items.enumerated().filter { !drop.contains($0.offset) }.map(\.element)
            }
        }
    }

    private func move(_ entries: [SetlistEntry], _ from: IndexSet, _ to: Int) {
        let source = IndexSet(from.map { Int(entries[$0].entryId) })
        let destination = to < entries.count ? Int(entries[to].entryId) : (setlist?.items.count ?? 0)
        try? library.update { d in
            d.updateSetlist(setlistId, now: LibraryModel.nowMs) { $0.items.move(fromOffsets: source, toOffset: destination) }
        }
    }

    private func addSeparator() {
        let title = separatorTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        try? library.update { d in d.updateSetlist(setlistId, now: LibraryModel.nowMs) { $0.items.append(SetlistItem(.separator(title))) } }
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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Tom e capo só neste repertório", isOn: $custom)
                    if custom {
                        Stepper("Tom: \(steps > 0 ? "+" : "")\(steps) semitons", value: $steps, in: -6...6)
                        Stepper("Capo: \(capo == 0 ? "sem" : "\(capo)ª casa")", value: $capo, in: 0...12)
                    }
                } footer: { Text("Desligado, vale o tom e o capo salvos na música.") }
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
        steps = item.transposeSteps ?? 0
        capo = item.playCapo ?? 0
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

/// Escolher músicas para o repertório, com busca e pastas.
struct SongPickerSheet: View {
    let setlistId: String
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var folder: String?
    @State private var chosen = Set<String>()
    @State private var asking = false
    @State private var tab = 0

    private var scores: [Score] {
        let q = TextNormalizer.normalize(query)
        let all = library.data.scores.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        return q.isEmpty ? all : all.filter { TextNormalizer.normalize($0.title + " " + $0.artist).contains(q) }
    }

    private var songs: [SongSummary] {
        var f = LibraryFilters(); f.query = query
        let tree = FolderTree(library.data.folders)
        let members = folder.map { library.data.folderLinks.songsUnder(tree, $0) }
        return LibrarySearch.filter(LibrarySearch.inFolder(library.data.songs.map(\.summary), members: members, f), f)
    }

    var body: some View {
        NavigationStack {
            list
            .environment(\.editMode, .constant(.active))
            .searchable(text: $query, prompt: "Pesquisar")
            .navigationTitle("Adicionar ao repertório")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    Picker("Pasta", selection: $folder) {
                        Text("Todas").tag(String?.none)
                        ForEach(FolderTree(library.data.folders).flattened()) { Text($0.name).tag(String?.some($0.id)) }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Adicionar (\(chosen.count))", action: add).disabled(chosen.isEmpty) }
            }
            .confirmationDialog("Já está no repertório", isPresented: $asking, titleVisibility: .visible) {
                Button("Pôr de novo assim mesmo") { commit(onlyMissing: false) }
                Button("Só as que faltam") { commit(onlyMissing: true) }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    @ViewBuilder private var list: some View {
        VStack(spacing: 0) {
            Picker("Tipo", selection: $tab) {
                Text("Cifras (\(songs.count))").tag(0)
                Text("Partituras (\(scores.count))").tag(1)
            }
            .pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 6)
            if tab == 0 {
                List(songs.map(\.id), id: \.self, selection: $chosen) { id in
                    if let s = songs.first(where: { $0.id == id }) {
                        VStack(alignment: .leading) {
                            Text(s.title).font(.headline)
                            Text(s.artist).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                List(scores.map { QueueId.score($0.id) }, id: \.self, selection: $chosen) { entry in
                    if let s = scores.first(where: { QueueId.score($0.id) == entry }) {
                        VStack(alignment: .leading) {
                            Text(s.title).font(.headline)
                            Text(s.artist).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func add() {
        if library.data.alreadyInSetlist(setlistId, songIds: Array(chosen)).isEmpty { commit(onlyMissing: false) } else { asking = true }
    }

    private func commit(onlyMissing: Bool) {
        let ordered = (songs.map(\.id) + scores.map { QueueId.score($0.id) }).filter(chosen.contains)
        try? library.update { $0.addToSetlist(setlistId, songIds: ordered, onlyMissing: onlyMissing, now: LibraryModel.nowMs) }
        dismiss()
    }
}

/// "Adicionar ao repertório" a partir de uma ou mais músicas da biblioteca.
struct AddToSetlistSheet: View {
    let ids: [String]
    private var songIds: [String] { ids }
    var onDone: () -> Void = {}
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var asking: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Repertórios") {
                    ForEach(library.data.setlists) { s in Button(s.name) { choose(s.id) } }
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
            .confirmationDialog("Já está no repertório", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible) {
                Button("Pôr de novo assim mesmo") { commit(asking, onlyMissing: false) }
                Button("Só as que faltam") { commit(asking, onlyMissing: true) }
                Button("Cancelar", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func choose(_ id: String) {
        if library.data.alreadyInSetlist(id, songIds: songIds).isEmpty { commit(id, onlyMissing: false) } else { asking = id }
    }

    private func commit(_ id: String?, onlyMissing: Bool) {
        guard let id else { return }
        try? library.update { $0.addToSetlist(id, songIds: songIds, onlyMissing: onlyMissing, now: LibraryModel.nowMs) }
        onDone(); dismiss()
    }

    private func create() {
        let setlist = SetlistData(name: newName.trimmingCharacters(in: .whitespaces), createdAt: LibraryModel.nowMs, updatedAt: LibraryModel.nowMs)
        try? library.update { $0.setlists.append(setlist) }
        commit(setlist.id, onlyMissing: false)
    }
}
