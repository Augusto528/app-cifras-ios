import CifrasCore
import SwiftUI

/// "Versões": lista, nova versão, renomear, tornar principal e usar uma versão (4.4).
struct VersionsSheet: View {
    let songId: String
    /// Dentro de um repertório: a versão escolhida vale para este item.
    var inSetlist = false
    var onPick: (String) -> Void
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var naming: NameTarget?
    @State private var name = ""

    struct NameTarget: Identifiable { let id = UUID(); var renaming: String? }
    private var namingShown: Binding<Bool> { Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }) }

    var body: some View {
        NavigationStack {
            List {
                ForEach(library.data.versions(of: songId)) { v in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(v.versionGroup == nil ? "Principal" : (v.versionName ?? "Sem nome")).font(.headline)
                            Text(v.originalKey.map { "Tom \($0)" } ?? "Sem tom").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if v.id == songId { Image(systemName: "checkmark").foregroundStyle(Palette.orange) }
                        Menu {
                            Button("Renomear", systemImage: "pencil") { name = v.versionName ?? ""; naming = NameTarget(renaming: v.id) }
                            if v.versionGroup != nil {
                                Button("Tornar principal", systemImage: "star") { try? library.update { $0.makeMainVersion(v.id) } }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { onPick(v.id); dismiss() }
                }
                if inSetlist {
                    Text("Escolher uma versão troca a música deste item; o tom e o capo do item voltam ao da versão.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Versões")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Nova versão", systemImage: "plus") { name = ""; naming = NameTarget(renaming: nil) }
                }
            }
            .alert(naming?.renaming == nil ? "Nova versão" : "Renomear versão", isPresented: namingShown) {
                TextField("Ex.: Acústica, Tom da banda", text: $name)
                Button("Salvar") { commit() }
                Button("Cancelar", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func commit() {
        guard let target = naming else { return }
        let text = name
        try? library.update { d in
            if let id = target.renaming { d.renameVersion(id, to: text) }
            else { d.newVersion(of: songId, name: text, now: LibraryModel.nowMs) }
        }
    }
}

/// "Histórico de edições": 20 últimas, com prévia e "Voltar para esta".
struct HistorySheet: View {
    let song: Song
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        NavigationStack {
            let entries = SongHistoryLog.entries(of: song.id, in: library.history)
            List {
                if entries.isEmpty {
                    Text("Ainda não há edições anteriores desta cifra.").foregroundStyle(.secondary)
                }
                ForEach(entries) { e in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(Date(timeIntervalSince1970: Double(e.savedAt) / 1000).formatted(date: .abbreviated, time: .shortened))
                                .font(.headline)
                            Spacer()
                            Button("Voltar para esta") { restore(e) }.buttonStyle(.bordered)
                        }
                        Text(preview(e)).font(.system(.caption, design: .monospaced)).lineLimit(8).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("Histórico de edições")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
            .alert("Não foi possível", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
        }
        .presentationDetents([.medium, .large])
    }

    private func preview(_ e: SongHistoryEntry) -> String {
        ([e.title + (e.artist.isEmpty ? "" : " – \(e.artist)"), ""] + ChordSheetFormatter.format(e.content).components(separatedBy: "\n")).joined(separator: "\n")
    }

    private func restore(_ e: SongHistoryEntry) {
        guard var current = library.song(song.id) else { return }
        current.title = e.title; current.artist = e.artist
        current.originalKey = e.originalKey; current.content = e.content
        do { try library.save(current); dismiss() } catch { self.error = error.localizedDescription }
    }
}

/// "Em quais eventos foi tocada": repertórios passados, "há X dias".
struct EventsSheet: View {
    let songId: String
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            let today = EpochDay.today
            let events = library.data.events(of: songId, today: today)
            List {
                if events.isEmpty { Text("Esta música ainda não foi tocada em nenhum evento passado.").foregroundStyle(.secondary) }
                ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(e.name).font(.headline)
                            Text(EpochDay.label(e.day)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(RelativeDays.ago(today - e.day)).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Eventos")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}

/// "Exportar PDF": cifra ou só a letra, no tom que está na tela; compartilhar ou salvar em Arquivos.
struct ExportSheet: View {
    let title: String
    let artist: String
    let info: String
    let shown: SongContent
    @Environment(\.dismiss) private var dismiss
    @State private var lyricsOnly = false
    @State private var url: URL?

    var body: some View {
        NavigationStack {
            Form {
                Picker("Conteúdo", selection: $lyricsOnly) {
                    Text("Cifra").tag(false); Text("Só letra").tag(true)
                }
                .pickerStyle(.segmented)
                if let url {
                    ShareLink(item: url) { Label("Compartilhar ou salvar em Arquivos", systemImage: "square.and.arrow.up") }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Exportar PDF")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
            .task(id: lyricsOnly) { url = make() }
        }
        .presentationDetents([.medium])
    }

    private func make() -> URL? {
        let rows = ExportLayout.rows(title: title, artist: artist, info: info, shown: shown, lyricsOnly: lyricsOnly)
        let safe = title.replacingOccurrences(of: "/", with: "-")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = dir.appendingPathComponent("\(safe)\(lyricsOnly ? " (letra)" : "").pdf")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try SongPDF.render(rows).write(to: file)
            return file
        } catch { return nil }
    }
}

/// Desenha as linhas em páginas A4 (595×842 pt, margem de 42 pt); acordes em azul.
enum SongPDF {
    static func render(_ rows: [ExportLayout.Row]) -> Data {
        let w = ExportLayout.pageWidth, h = ExportLayout.pageHeight, m = ExportLayout.margin
        let size = ExportLayout.fontSize(for: rows)
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: w, height: h))
        return renderer.pdfData { ctx in
            var y = m
            ctx.beginPage()
            for row in rows {
                let (font, color, gap) = style(row.kind, size)
                let lineHeight = font.lineHeight + gap
                if y + lineHeight > h - m { ctx.beginPage(); y = m }
                (row.text as NSString).draw(at: CGPoint(x: m, y: y), withAttributes: [.font: font, .foregroundColor: color])
                y += lineHeight
            }
        }
    }

    private static func style(_ kind: ExportLayout.Kind, _ size: Double) -> (UIFont, UIColor, CGFloat) {
        let mono = { (weight: UIFont.Weight) in UIFont.monospacedSystemFont(ofSize: size, weight: weight) }
        switch kind {
        case .title: return (.boldSystemFont(ofSize: 18), .black, 2)
        case .subtitle: return (.systemFont(ofSize: 11), .darkGray, 1)
        case .label: return (.boldSystemFont(ofSize: size + 1), UIColor(red: 0.7, green: 0.3, blue: 0.0, alpha: 1), 2)
        case .chords: return (mono(.bold), UIColor(red: 21 / 255, green: 101 / 255, blue: 192 / 255, alpha: 1), 0)
        case .lyric, .tab: return (mono(.regular), .black, 1)
        case .comment: return (.italicSystemFont(ofSize: size), .darkGray, 1)
        case .blank: return (mono(.regular), .black, 0)
        }
    }
}
