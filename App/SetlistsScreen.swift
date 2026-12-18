import CifrasCore
import SwiftUI

/// Dias desde 1970-01-01 pela data local (como o `eventDate` do Android).
enum EpochDay {
    private static var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    static func of(_ date: Date) -> Int64 {
        let p = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let local = utc.date(from: p) ?? date
        return Int64((local.timeIntervalSince1970 / 86400).rounded(.down))
    }

    static func date(_ day: Int64) -> Date {
        let p = utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(day) * 86400))
        return Calendar.current.date(from: p) ?? Date()
    }

    static var today: Int64 { of(Date()) }

    /// "hoje", "amanhã" ou "sáb., 20 de dez.".
    static func label(_ day: Int64) -> String {
        switch day - today {
        case 0: return "hoje"
        case 1: return "amanhã"
        default:
            let f = DateFormatter()
            f.locale = Locale(identifier: "pt_BR")
            f.dateFormat = "EEE., d 'de' MMM."
            return f.string(from: date(day))
        }
    }
}

/// Lista de repertórios (4.6): próximos, sem data e arquivados.
struct SetlistsScreen: View {
    @Environment(LibraryModel.self) private var library
    @State private var query = ""
    @State private var when = SetlistWhen.all
    @State private var prompt: Prompt?
    @State private var name = ""
    @State private var dateFor: String?
    @State private var deleting: String?
    @State private var importing = false
    @State private var shareURL: URL?
    @State private var error: String?

    struct Prompt: Identifiable { let id = UUID(); var renaming: String? }

    private var groups: SetlistGroups {
        SetlistGroups.of(library.data.setlists.map { $0.summary(in: library.data) }, today: EpochDay.today, query: query, show: when)
    }

    var body: some View {
        NavigationStack {
            let g = groups
            List {
                Picker("Mostrar", selection: $when) {
                    Text("Todos").tag(SetlistWhen.all); Text("Próximos").tag(SetlistWhen.upcoming); Text("Arquivados").tag(SetlistWhen.archived)
                }
                .pickerStyle(.segmented)
                if g.isEmpty {
                    ContentUnavailableView(library.data.setlists.isEmpty ? "Nenhum repertório" : "Nada encontrado", systemImage: "list.bullet.rectangle",
                                           description: Text(library.data.setlists.isEmpty ? "Toque em + para criar o primeiro." : "Tente outra busca."))
                }
                section("Próximos", g.upcoming)
                section("Sem data", g.undated)
                section("Arquivados", g.archived)
            }
            .searchable(text: $query, prompt: "Pesquisar repertórios")
            .navigationTitle("Repertórios")
            .navigationDestination(for: String.self) { SetlistDetailView(setlistId: $0) }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Importar repertório recebido", systemImage: "square.and.arrow.down") { importing = true }
                    Button("Novo repertório", systemImage: "plus") { name = ""; prompt = Prompt() }
                }
            }
            .restoreFlow(importing: $importing)
            .alert(prompt?.renaming == nil ? "Novo repertório" : "Renomear", isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } }), presenting: prompt) { p in
                TextField("Nome", text: $name)
                Button("Salvar") { save(p) }
                Button("Cancelar", role: .cancel) {}
            }
            .sheet(item: Binding(get: { dateFor.map { DateTarget(id: $0) } }, set: { dateFor = $0?.id })) { DateSheet(setlistId: $0.id) }
            .sheet(item: $shareURL) { url in ShareSheet(url: url) }
            .confirmationDialog("Excluir o repertório?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Excluir", role: .destructive) {
                    if let id = deleting { run { try library.update { $0.setlists.removeAll { $0.id == id } } } }
                    deleting = nil
                }
            } message: { Text("As músicas continuam na biblioteca.") }
            .alert("Cifras", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ list: [Setlist]) -> some View {
        if !list.isEmpty {
            Section(title) { ForEach(list) { row($0) } }
        }
    }

    private func row(_ s: Setlist) -> some View {
        NavigationLink(value: s.id) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.name).font(.headline)
                HStack(spacing: 8) {
                    if let d = s.eventDate { Label(EpochDay.label(d), systemImage: "calendar") }
                    Text("\(s.songCount) item(ns)")
                    if let t = SetlistGroups.duration(s.totalSeconds) { Text(t + (s.untimed > 0 ? "+" : "")) }
                }
                .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .contextMenu {
            Button("Renomear", systemImage: "pencil") { name = s.name; prompt = Prompt(renaming: s.id) }
            Button("Data do evento", systemImage: "calendar") { dateFor = s.id }
            Button("Duplicar", systemImage: "plus.square.on.square") { run { try library.update { $0.duplicateSetlist(s.id, now: LibraryModel.nowMs) } } }
            Button("Compartilhar", systemImage: "square.and.arrow.up") { run { shareURL = try library.shareSetlist(s.id) } }
            Button("Excluir", systemImage: "trash", role: .destructive) { deleting = s.id }
        }
    }

    private func save(_ p: Prompt) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        run {
            try library.update { d in
                if let id = p.renaming { d.updateSetlist(id, now: LibraryModel.nowMs) { $0.name = n } }
                else { d.setlists.append(SetlistData(name: n, createdAt: LibraryModel.nowMs, updatedAt: LibraryModel.nowMs)) }
            }
        }
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

struct DateTarget: Identifiable { let id: String }

/// Escolher ou tirar a data do evento.
struct DateSheet: View {
    let setlistId: String
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Dia do evento", selection: $date, displayedComponents: .date).datePickerStyle(.graphical)
                Button("Sem data", role: .destructive) { set(nil) }
            }
            .navigationTitle("Data do evento")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar") { set(EpochDay.of(date)) } }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let d = library.data.setlist(setlistId)?.eventDate { date = EpochDay.date(d) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func set(_ day: Int64?) {
        try? library.update { $0.updateSetlist(setlistId, now: LibraryModel.nowMs) { $0.eventDate = day } }
        dismiss()
    }
}

/// Compartilhar o .zip do repertório (AirDrop, Drive, Mensagens…).
struct ShareSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "doc.zipper").font(.system(size: 56)).foregroundStyle(Palette.orange)
                Text(url.lastPathComponent).font(.headline)
                ShareLink(item: url) { Label("Enviar", systemImage: "square.and.arrow.up") }.buttonStyle(.borderedProminent)
                Text("Quem receber abre o app, vai em Repertórios e toca em \"Importar repertório recebido\".")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}
