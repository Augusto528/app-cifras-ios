import CifrasCore
import SwiftUI

/// Calendário (4.12): tocadas (datas dos repertórios) e ensaios, com o dia escolhido e os próximos eventos.
struct CalendarScreen: View {
    @Environment(LibraryModel.self) private var library
    @AppStorage(Prefs.colorEvents) private var eventPref = ""
    @AppStorage(Prefs.colorRehearsals) private var rehearsalPref = ""
    @State private var month = CalendarMonth(containing: EpochDay.today)
    @State private var day = EpochDay.today
    @State private var width: CGFloat = 0
    @State private var openSetlist: String?
    @State private var sheet: RehearsalTarget?

    private struct RehearsalTarget: Identifiable { let id = UUID(); var rehearsalId: String? }

    private func color(_ e: CalendarEvent) -> Color {
        e.isRehearsal ? Color(pref: rehearsalPref) ?? Palette.rehearsal : Color(pref: eventPref) ?? Palette.event
    }

    var body: some View {
        let events = library.data.calendarEvents
        let byDay = Dictionary(grouping: events, by: \.day)
        let wide = width >= 600
        ScrollView {
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
            layout {
                VStack(alignment: .leading, spacing: 20) {
                    monthGrid(byDay, cell: (width - 32) * (wide ? 2 / 3 : 1) / 7)
                    legend
                    if wide { upcoming(events) }
                }
                .frame(width: wide ? (width - 52) * 2 / 3 : nil)
                VStack(alignment: .leading, spacing: 20) {
                    dayPanel(byDay[day] ?? [])
                    if !wide { upcoming(events) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("Calendário")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Hoje") { day = EpochDay.today; month = CalendarMonth(containing: day) } }
        .navigationDestination(item: $openSetlist) { SetlistDetailView(setlistId: $0) }
        .sheet(item: $sheet) { RehearsalSheet(rehearsalId: $0.rehearsalId, day: day) }
    }

    // MARK: Mês

    private func monthGrid(_ byDay: [Int64: [CalendarEvent]], cell: CGFloat) -> some View {
        let days = month.days
        return VStack(spacing: 4) {
            HStack {
                Button("Mês anterior", systemImage: "chevron.left") { month = month.adding(-1) }
                Spacer()
                Text(EpochDay.format(month.firstDay, "MMMM 'de' yyyy").capitalizedFirst).font(.title2.bold())
                Spacer()
                Button("Próximo mês", systemImage: "chevron.right") { month = month.adding(1) }
            }
            .labelStyle(.iconOnly).font(.title3).padding(.vertical, 8)
            HStack(spacing: 4) {
                ForEach(Array(["D", "S", "T", "Q", "Q", "S", "S"].enumerated()), id: \.offset) { _, d in
                    Text(d).font(.caption.bold()).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(days, id: \.self) { d in dayCell(d, byDay[d] ?? [], bars: cell >= 56) }
            }
        }
    }

    private func dayCell(_ d: Int64, _ events: [CalendarEvent], bars: Bool) -> some View {
        Button { day = d } label: {
            VStack(spacing: 3) {
                Text("\(CalendarMonth.dayOfMonth(d))").font(.subheadline.monospacedDigit().weight(d == EpochDay.today ? .bold : .regular))
                    .frame(width: 28, height: 28)
                    .overlay { if d == EpochDay.today { Circle().strokeBorder(.area, lineWidth: 2) } }
                if bars {
                    ForEach(events.prefix(3)) { e in
                        Text(e.title).font(.caption2.weight(.medium)).lineLimit(events.count == 1 ? 2 : 1)
                            .padding(.horizontal, 4).padding(.vertical, 1).frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(.white).background(color(e), in: RoundedRectangle(cornerRadius: 4))
                    }
                    if events.count > 3 { Text("+\(events.count - 3)").font(.caption2).foregroundStyle(.secondary) }
                } else {
                    HStack(spacing: 2) { ForEach(events.prefix(4)) { Circle().fill(color($0)).frame(width: 6, height: 6) } }
                }
                Spacer(minLength: 0)
            }
            .padding(3).frame(maxWidth: .infinity, minHeight: bars ? 96 : 48)
            .background(d == day ? AnyShapeStyle(.areaSecondary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
            .opacity(month.contains(d) ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(([EpochDay.label(d)] + events.map { ($0.isRehearsal ? "Ensaio " : "Tocada ") + $0.title }).joined(separator: ", "))
        .accessibilityAddTraits(d == day ? .isSelected : [])
    }

    /// Tocar na cor muda a cor.
    private var legend: some View {
        HStack(spacing: 24) {
            ColorPicker("Tocadas", selection: Binding(get: { Color(pref: eventPref) ?? Palette.event }, set: { eventPref = String($0.argb) }), supportsOpacity: false)
            ColorPicker("Ensaios", selection: Binding(get: { Color(pref: rehearsalPref) ?? Palette.rehearsal }, set: { rehearsalPref = String($0.argb) }), supportsOpacity: false)
        }
        .font(.subheadline).fixedSize()
    }

    // MARK: Dia e próximos

    private func dayPanel(_ events: [CalendarEvent]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(EpochDay.label(day)).font(.title3.bold())
            if events.isEmpty { Text("Nada marcado neste dia.").foregroundStyle(.secondary) }
            ForEach(events) { eventCard($0, detail: $0.isRehearsal ? "Ensaio" : "Tocada") }
            Button("Marcar ensaio", systemImage: "calendar.badge.plus") { sheet = RehearsalTarget() }.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder private func upcoming(_ events: [CalendarEvent]) -> some View {
        let next = events.filter { $0.day >= EpochDay.today }.prefix(8)
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Próximos eventos").font(.title3.bold())
                ForEach(next) { eventCard($0, detail: ($0.isRehearsal ? "Ensaio · " : "") + EpochDay.labelWithCountdown($0.day)) }
            }
        }
    }

    /// Tocada abre o repertório; ensaio abre a edição (e, se for de um repertório, tem também "Abrir").
    private func eventCard(_ e: CalendarEvent, detail: String) -> some View {
        HStack {
            Button {
                if let r = e.rehearsalId { sheet = RehearsalTarget(rehearsalId: r) } else { openSetlist = e.setlistId }
            } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 3).fill(color(e)).frame(width: 6, height: 36)
                    VStack(alignment: .leading) {
                        Text(e.title).font(.headline)
                        Text([detail, e.note].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if e.isRehearsal, let id = e.setlistId { Button("Abrir") { openSetlist = id }.buttonStyle(.bordered) }
        }
        .padding(12).cardBackground()
    }
}

/// Marcar ou editar um ensaio: dia, repertório (ou avulso) e nome ou observação.
struct RehearsalSheet: View {
    var rehearsalId: String?
    /// Dia sugerido para um ensaio novo.
    let day: Int64
    /// Aberto de dentro de um repertório: ele já vem escolhido e não muda.
    var fixedSetlist: String?
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var setlistId: String?
    @State private var title = ""
    @State private var loaded = false
    @State private var confirmDelete = false

    /// Os próximos primeiro, depois os sem data e os que já passaram.
    private var setlists: [Setlist] {
        let g = SetlistGroups.of(library.data.setlists.map { $0.summary(in: library.data) }, today: EpochDay.today)
        return g.upcoming + g.undated + g.archived
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Dia", selection: $date, displayedComponents: .date)
                if let fixedSetlist {
                    LabeledContent("Repertório", value: library.data.setlist(fixedSetlist)?.name ?? "")
                } else {
                    Picker("Repertório", selection: $setlistId) {
                        Text("Avulso (sem repertório)").tag(String?.none)
                        ForEach(setlists) { Text($0.name).tag(String?.some($0.id)) }
                    }
                }
                TextField(setlistId == nil ? "Nome (Ex.: Ensaio do coral)" : "Observação (Ex.: 19h na igreja)", text: $title)
                    .onChange(of: title) { _, v in if v.count > 60 { title = String(v.prefix(60)) } }
                if rehearsalId != nil { Button("Excluir ensaio", role: .destructive) { confirmDelete = true } }
            }
            .navigationTitle(rehearsalId == nil ? "Marcar ensaio" : "Ensaio")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar", action: save) }
            }
            .confirmationDialog("Excluir este ensaio?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Excluir", role: .destructive) {
                    if let rehearsalId { try? library.update { $0.deleteRehearsal(rehearsalId) } }
                    dismiss()
                }
            }
            .onAppear(perform: load)
        }
        .environment(\.locale, Locale(identifier: "pt_BR"))
        .presentationDetents([.medium, .large])
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let found = rehearsalId.flatMap(library.data.rehearsal)
        date = EpochDay.date(found?.rehearsal.day ?? day)
        setlistId = found?.setlistId ?? fixedSetlist
        title = found?.rehearsal.title ?? ""
    }

    private func save() {
        let r = Rehearsal(id: rehearsalId ?? UUID().uuidString, day: EpochDay.of(date), title: title.trimmingCharacters(in: .whitespaces))
        try? library.update { $0.saveRehearsal(r, setlistId: setlistId) }
        dismiss()
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
