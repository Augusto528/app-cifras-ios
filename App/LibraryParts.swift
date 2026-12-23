import CifrasCore
import SwiftUI

// Partes iguais em Cifras, Partituras e Repertórios.

/// Calendário e Configurações, no topo de todas as abas (Configurações sempre por último).
struct HomeButtons: View {
    @Binding var calendar: Bool
    @Binding var settings: Bool

    var body: some View {
        Button("Calendário", systemImage: "calendar") { calendar = true }
        Button("Configurações", systemImage: "gearshape") { settings = true }
    }
}

extension View {
    func homeDestinations(calendar: Binding<Bool>, settings: Binding<Bool>) -> some View {
        navigationDestination(isPresented: calendar) { CalendarScreen() }
            .sheet(isPresented: settings) { SettingsView() }
    }
}

/// Abas de categoria com a quantidade em cada uma. A escolha vale para Cifras e Partituras.
struct CategoryTabs: View {
    /// Categoria de cada item da tela (nula = sem categoria).
    let groupIds: [String?]
    @Environment(LibraryModel.self) private var library
    @State private var editing = false

    var body: some View {
        let sections = LibrarySearch.grouped(groupIds, groups: library.data.groups, groupOf: { $0 })
        if sections.contains(where: { $0.0 != nil }) {
            let ids = sections.map { $0.0?.id ?? LibrarySearch.noGroup }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Pill(title: "Todas \(groupIds.count)", on: library.category.map(ids.contains) != true) { library.category = nil }
                    ForEach(Array(sections.enumerated()), id: \.offset) { i, section in
                        Pill(title: "\(section.0?.name ?? "Sem categoria") \(section.1.count)", on: library.category == ids[i]) {
                            library.category = ids[i]
                        }
                    }
                    Button("Editar categorias", systemImage: "pencil") { editing = true }.labelStyle(.iconOnly).padding(.horizontal, 8)
                }
            }
            .sheet(isPresented: $editing) { CategoriesView() }
        }
    }
}

/// Menu "Categoria" de um item ou da seleção.
struct CategoryMenu: View {
    let choose: (String?) -> Void
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Menu("Categoria", systemImage: "tag") {
            ForEach(library.data.groups.sorted { $0.position < $1.position }) { g in Button(g.name) { choose(g.id) } }
            Button("Nenhuma") { choose(nil) }
        }
    }
}

/// Pastas em blocos coloridos no topo; dentro de uma pasta, o caminho e as subpastas.
struct FolderStrip: View {
    @Binding var folderId: String?
    let count: (Folder) -> Int
    @Environment(LibraryModel.self) private var library
    @State private var renaming: Folder?
    @State private var name = ""
    @State private var deleting: Folder?

    private var tree: FolderTree { FolderTree(library.data.folders) }

    static let colors: [(String, Int64)] = [
        ("Azul", 0xFF1E6FD9), ("Verde", 0xFF2E8B57), ("Vermelho", 0xFFD32F2F), ("Laranja", 0xFFF57C00), ("Amarelo", 0xFFF9A825),
        ("Roxo", 0xFF8E24AA), ("Rosa", 0xFFD81B60), ("Turquesa", 0xFF00897B), ("Marrom", 0xFF6D4C41), ("Grafite", 0xFF546E7A),
    ]

    var body: some View {
        let folders = tree.children(folderId)
        VStack(alignment: .leading, spacing: 12) {
            if folderId != nil { path }
            if !folders.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) { ForEach(folders) { block($0) } }
                }
            }
        }
        .alert("Renomear pasta", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { f in
            TextField("Nome", text: $name)
            Button("Salvar") {
                let n = name.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { change(f.id) { $0.name = n } }
            }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("Excluir a pasta \"\(deleting?.name ?? "")\"?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { f in
            Button("Excluir pasta", role: .destructive) { try? library.update { $0.deleteFolder(f.id) } }
        } message: { _ in Text("As músicas e partituras continuam na biblioteca.") }
    }

    private var path: some View {
        HStack(spacing: 6) {
            Button("Voltar", systemImage: "chevron.left") { folderId = tree[folderId]?.parentId }.labelStyle(.iconOnly)
            Button("Início") { folderId = nil }
            ForEach(tree.path(folderId)) { f in
                Text("›").foregroundStyle(.secondary)
                Button(f.name) { folderId = f.id }
            }
        }
        .font(.subheadline)
    }

    private func block(_ f: Folder) -> some View {
        let color = f.color.map(Color.init(argb:)) ?? Palette.orange
        let n = count(f)
        return HStack(spacing: 10) {
            Button { folderId = f.id } label: {
                HStack(spacing: 10) {
                    Image(systemName: "folder.fill").font(.title2).foregroundStyle(color)
                    VStack(alignment: .leading) {
                        Text(f.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(n == 1 ? "1 item" : "\(n) itens").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu { menu(f) } label: { Image(systemName: "ellipsis").frame(width: 28, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel("Opções da pasta \(f.name)")
        }
        .padding(.horizontal, 12).frame(width: 188, height: 64)
        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 16))
        .contextMenu { menu(f) }
    }

    @ViewBuilder private func menu(_ f: Folder) -> some View {
        Button("Renomear", systemImage: "pencil") { name = f.name; renaming = f }
        Menu("Mudar a cor", systemImage: "paintpalette") {
            ForEach(Self.colors, id: \.1) { c in Button(c.0) { change(f.id) { $0.color = c.1 } } }
        }
        Menu("Mover para…", systemImage: "folder") {
            if f.parentId != nil { Button("Início") { change(f.id) { $0.parentId = nil } } }
            ForEach(tree.flattened().filter { $0.id != f.parentId && tree.canMove(f.id, to: $0.id) }) { to in
                Button(to.name) { change(f.id) { $0.parentId = to.id } }
            }
        }
        Button("Excluir pasta", systemImage: "trash", role: .destructive) { deleting = f }
    }

    private func change(_ id: String, _ edit: (inout Folder) -> Void) {
        try? library.update { d in if let i = d.folders.firstIndex(where: { $0.id == id }) { edit(&d.folders[i]) } }
    }
}

/// Recentes / Mais tocadas em pílulas, com o botão de filtros na ponta.
struct QuickRow<Filters: View>: View {
    struct Item: Identifiable { let id: String; let title: String; let detail: String? }

    let recent: [Item]
    let mostPlayed: [Item]
    /// As pílulas só aparecem no início, sem pesquisa.
    let showItems: Bool
    let open: (String) -> Void
    @ViewBuilder let filters: Filters
    @State private var most = false

    var body: some View {
        HStack(spacing: 8) {
            if showItems {
                toggle("Recentes", "clock", on: !most) { most = false }
                toggle("Mais tocadas", "chart.line.uptrend.xyaxis", on: most) { most = true }
                let items = most ? mostPlayed : recent
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(items) { i in
                            Pill(title: i.title + (i.detail.map { " · \($0)" } ?? ""), on: false) { open(i.id) }
                        }
                        if items.isEmpty { Text("Nada por aqui ainda.").font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
            } else {
                Spacer()
            }
            filters
        }
    }

    private func toggle(_ name: String, _ icon: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 40, height: 40)
                .foregroundStyle(on ? AnyShapeStyle(.onAreaContainer) : AnyShapeStyle(.secondary))
                .background(on ? AnyShapeStyle(.areaContainer) : AnyShapeStyle(.clear), in: Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Categorias da biblioteca: criar, renomear, reordenar e excluir.
struct CategoriesView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""

    private var sorted: [LibraryGroup] { library.data.groups.sorted { $0.position < $1.position } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(sorted) { g in TextField("Nome", text: nameBinding(g)) }
                        .onDelete(perform: remove)
                        .onMove(perform: move)
                } footer: {
                    Text("Excluir uma categoria não apaga nada: as músicas e partituras continuam na biblioteca, sem categoria.")
                }
                Section("Nova categoria") {
                    HStack {
                        TextField("Ex.: Louvor, Natal, Ensaio", text: $newName)
                        Button("Criar", action: create).disabled(!newName.isNotBlankUI)
                    }
                }
            }
            .navigationTitle("Categorias")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Pronto") { dismiss() } }
                ToolbarItem(placement: .cancellationAction) { EditButton() }
            }
        }
    }

    private func nameBinding(_ g: LibraryGroup) -> Binding<String> {
        Binding(get: { g.name }, set: { value in
            try? library.update { d in
                if let i = d.groups.firstIndex(where: { $0.id == g.id }) { d.groups[i].name = String(value.prefix(40)) }
            }
        })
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
        try? library.createCategory(newName)
        newName = ""
    }
}

extension LibraryModel {
    /// Cria a categoria no fim da lista e devolve o id.
    @discardableResult
    func createCategory(_ name: String) throws -> String {
        let id = UUID().uuidString
        let clean = String(name.trimmingCharacters(in: .whitespaces).prefix(40))
        try update { d in
            d.groups.append(LibraryGroup(id: id, name: clean, position: (d.groups.map(\.position).max() ?? -1) + 1))
        }
        return id
    }
}
