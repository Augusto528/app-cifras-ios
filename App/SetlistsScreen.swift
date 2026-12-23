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

    /// "Hoje · qua., 23 de dez.", "Amanhã · …" ou "sex., 1 de jan. de 2027" (o ano só quando é outro).
    static func label(_ day: Int64) -> String {
        let sameYear = CalendarMonth(containing: day).year == CalendarMonth(containing: today).year
        let text = format(day, sameYear ? "EEE, d 'de' MMM" : "EEE, d 'de' MMM 'de' yyyy")
        switch day - today {
        case 0: return "Hoje · " + text
        case 1: return "Amanhã · " + text
        default: return text
        }
    }

    /// "23/12".
    static func short(_ day: Int64) -> String { format(day, "dd/MM") }

    static func format(_ day: Int64, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.dateFormat = pattern
        return f.string(from: date(day))
    }

    /// "sex., 1 de jan. · Faltam 9 dias".
    static func labelWithCountdown(_ day: Int64) -> String {
        [label(day), SetlistGroups.countdown(day, today: today)].compactMap { $0 }.joined(separator: " · ")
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
    @State private var showCalendar = false
    @State private var showSettings = false
    @State private var showArchived = false
    @State private var route: ViewerRoute?

    struct Prompt: Identifiable { let id = UUID(); var renaming: String? }

    private var groups: SetlistGroups {
        SetlistGroups.of(library.data.setlists.map { $0.summary(in: library.data) }, today: EpochDay.today, query: query, show: when)
    }

    var body: some View {
        NavigationStack {
            let g = groups
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Pill(title: "Todos", on: when == .all) { when = .all }
                        Pill(title: "Próximos", on: when == .upcoming) { when = .upcoming }
                        Pill(title: "Arquivados", on: when == .archived) { when = .archived }
                    }
                    if g.isEmpty {
                        ContentUnavailableView(library.data.setlists.isEmpty ? "Nenhum repertório" : "Nada encontrado", systemImage: "list.bullet.rectangle",
                                               description: Text(library.data.setlists.isEmpty ? "Toque em + para criar o primeiro." : "Tente outra busca."))
                    }
                    if let next = g.upcoming.first {
                        title("Próximos")
                        highlight(next)
                        grid(Array(g.upcoming.dropFirst()))
                    }
                    if !g.undated.isEmpty { title("Sem data"); grid(g.undated) }
                    if !g.archived.isEmpty {
                        let open = showArchived || when == .archived || query.isNotBlankUI
                        Button { showArchived.toggle() } label: {
                            Label("Arquivados (\(g.archived.count))", systemImage: open ? "chevron.down" : "chevron.right").font(.headline)
                        }
                        .buttonStyle(.plain)
                        if open { grid(g.archived) }
                    }
                }
                .padding(.horizontal).padding(.bottom, 100)
            }
            .overlay(alignment: .bottomTrailing) {
                Button { name = ""; prompt = Prompt() } label: { PlusLabel() }.padding(24).accessibilityLabel("Novo repertório")
            }
            .searchable(text: $query, prompt: "Pesquisar repertórios")
            .navigationTitle("Repertórios")
            .navigationDestination(for: String.self) { SetlistDetailView(setlistId: $0) }
            .navigationDestination(item: $route) { SongViewerView(route: $0) }
            .homeDestinations(calendar: $showCalendar, settings: $showSettings)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Importar repertório recebido", systemImage: "square.and.arrow.down") { importing = true }
                    HomeButtons(calendar: $showCalendar, settings: $showSettings)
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

    private func title(_ text: String) -> some View { Text(text).font(.headline) }

    private func grid(_ list: [Setlist]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) { ForEach(list) { card($0) } }
    }

    /// O próximo repertório, em destaque na largura toda, com o botão Tocar.
    private func highlight(_ s: Setlist) -> some View {
        HStack(spacing: 16) {
            NavigationLink(value: s.id) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.name).font(.title2.bold())
                    if let d = s.eventDate { Text(EpochDay.labelWithCountdown(d)) }
                    Text(detail(s)).font(.subheadline).opacity(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { play(s.id) } label: { Label("Tocar", systemImage: "play.fill").font(.headline).padding(.horizontal, 20).frame(height: 56) }
                .buttonStyle(.plain).foregroundStyle(.background).background(.area, in: Capsule())
            menu(s)
        }
        .padding(20)
        .foregroundStyle(.onAreaContainer)
        .background(AreaGradient(), in: RoundedRectangle(cornerRadius: 24))
    }

    private func card(_ s: Setlist) -> some View {
        HStack {
            NavigationLink(value: s.id) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.name).font(.headline).lineLimit(2)
                    if let d = s.eventDate { Text(EpochDay.label(d)).font(.subheadline) }
                    Text(detail(s)).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            menu(s)
        }
        .padding(16)
        .cardBackground()
    }

    /// "7 músicas · ≈ 45 min + 2 sem duração".
    private func detail(_ s: Setlist) -> String {
        let count = s.songCount == 1 ? "1 música" : "\(s.songCount) músicas"
        guard let t = SetlistGroups.duration(s.totalSeconds) else { return count }
        return "\(count) · ≈ \(t)" + (s.untimed > 0 ? " + \(s.untimed) sem duração" : "")
    }

    private func menu(_ s: Setlist) -> some View {
        Menu {
            Button("Renomear", systemImage: "pencil") { name = s.name; prompt = Prompt(renaming: s.id) }
            Button(s.eventDate == nil ? "Data do evento" : "Mudar a data", systemImage: "calendar") { dateFor = s.id }
            Button("Duplicar", systemImage: "plus.square.on.square") { run { try library.update { $0.duplicateSetlist(s.id, now: LibraryModel.nowMs) } } }
            Button("Compartilhar", systemImage: "square.and.arrow.up") { run { shareURL = try library.shareSetlist(s.id) } }
            Button("Excluir", systemImage: "trash", role: .destructive) { deleting = s.id }
        } label: { Image(systemName: "ellipsis").frame(width: 36, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel("Opções de \(s.name)")
    }

    private func play(_ id: String) {
        let q = library.data.playQueue(setlist: id)
        if !q.songIds.isEmpty { route = ViewerRoute(songIds: q.songIds, setlistId: id, itemIndexes: q.itemIndexes) }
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
                Image(systemName: "doc.zipper").font(.system(size: 56)).foregroundStyle(.area)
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
