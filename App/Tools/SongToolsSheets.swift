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
                            Text(v.versionGroup == nil ? ["Principal", v.versionName].compactMap { $0 }.joined(separator: " · ") : (v.versionName ?? "Sem nome")).font(.headline)
                            Text(v.originalKey.map { "Tom \($0)" } ?? "Sem tom").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if v.id == songId { Image(systemName: "checkmark").foregroundStyle(.area) }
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

/// "Exportar PDF" de uma cifra ou de um repertório: cifra ou só a letra, com ou sem as partituras.
struct ExportSheet: View {
    let fileName: String
    let hasScores: Bool
    /// Conteúdo do PDF: (só letra, incluir partituras).
    let parts: @Sendable (Bool, Bool) -> [ExportPart]
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var lyricsOnly = false
    @State private var includeScores = true
    @State private var url: URL?
    @State private var error: String?

    private struct Options: Equatable { let lyrics: Bool, scores: Bool }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Conteúdo", selection: $lyricsOnly) {
                    Text("Cifra").tag(false); Text("Só letra").tag(true)
                }
                .pickerStyle(.segmented)
                if hasScores { Toggle("Incluir partituras (PDF)", isOn: $includeScores) }
                if let url {
                    ShareLink(item: url) { Label("Compartilhar ou salvar em Arquivos", systemImage: "square.and.arrow.up") }
                } else if let error {
                    Text(error).foregroundStyle(.red)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Exportar PDF")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
            .task(id: Options(lyrics: lyricsOnly, scores: includeScores)) { await make() }
        }
        .presentationDetents([.medium])
    }

    private func make() async {
        url = nil; error = nil
        let lyrics = lyricsOnly, scores = hasScores && includeScores, parts = parts, files = library.files
        let safe = fileName.replacingOccurrences(of: "/", with: "-")
        let result = await Task.detached { () -> Result<URL, Error> in
            Result {
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let file = dir.appendingPathComponent("\(safe)\(lyrics ? " (letra)" : "").pdf")
                try SongPDF.render(parts(lyrics, scores), lyricsOnly: lyrics, pdf: files.pdfURL).write(to: file)
                return file
            }
        }.value
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let file): url = file
        case .failure(let e): error = "Não foi possível gerar o PDF: \(e.localizedDescription)"
        }
    }
}

/// Desenha em páginas A4 (595×842 pt, margem de 42 pt); acordes em azul, número da página no rodapé.
enum SongPDF {
    private static let w = ExportLayout.pageWidth, h = ExportLayout.pageHeight, m = ExportLayout.margin

    static func render(_ parts: [ExportPart], lyricsOnly: Bool, pdf: (String) -> URL) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: w, height: h))
        return renderer.pdfData { ctx in
            var y = 0.0, number = 0, afterText = false
            func newPage() {
                ctx.beginPage()
                number += 1
                y = m
                let text = "\(number)" as NSString
                let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.gray]
                text.draw(at: CGPoint(x: (w - text.size(withAttributes: attributes).width) / 2, y: h - 26), withAttributes: attributes)
            }
            for (i, part) in parts.enumerated() {
                switch part {
                case .rows(let rows):
                    // "Só letra": 13 pt, e a música seguinte continua na mesma página quando cabe inteira.
                    let size = lyricsOnly ? 13 : ExportLayout.fontSize(for: rows)
                    let lines = rows.map { line($0, size, lyricsOnly: lyricsOnly) }
                    let total = lines.reduce(0) { $0 + $1.height }
                    if lyricsOnly, afterText, i > 1, y + 24 + total <= h - m { y += 24 } else { newPage() }
                    for l in lines {
                        if y + l.height > h - m { newPage() }
                        l.text.draw(with: CGRect(x: m, y: y, width: l.width, height: l.height), options: .usesLineFragmentOrigin, context: nil)
                        y += l.height
                    }
                    afterText = true
                case .score(let id):
                    guard let doc = CGPDFDocument(pdf(id) as CFURL) else { continue }
                    for p in 1...max(doc.numberOfPages, 1) {
                        guard let page = doc.page(at: p) else { continue }
                        newPage()
                        draw(page, in: CGRect(x: 0, y: 0, width: w, height: h - 32), ctx.cgContext)
                    }
                    afterText = false
                }
            }
        }
    }

    /// A página original (em vetor), centralizada e ajustada à folha.
    private static func draw(_ page: CGPDFPage, in area: CGRect, _ cg: CGContext) {
        cg.saveGState()
        cg.translateBy(x: 0, y: area.maxY)
        cg.scaleBy(x: 1, y: -1)
        let rect = CGRect(origin: .zero, size: area.size)
        // shortcut: página menor que A4 fica no tamanho original, sem ampliar; ampliar se alguém sentir falta.
        cg.concatenate(page.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true))
        cg.clip(to: page.getBoxRect(.cropBox))
        cg.drawPDFPage(page)
        cg.restoreGState()
    }

    private static func line(_ row: ExportLayout.Row, _ size: Double, lyricsOnly: Bool) -> (text: NSAttributedString, width: Double, height: Double) {
        var (font, color, gap) = style(row.kind, size)
        if lyricsOnly, row.kind == .lyric { font = .systemFont(ofSize: size) }
        // Espaço no fim: linha vazia também precisa ter altura.
        let text = NSAttributedString(string: row.text.isEmpty ? " " : row.text, attributes: [.font: font, .foregroundColor: color])
        // Acordes e tablatura não quebram: a quebra tiraria o acorde de cima da sílaba.
        let wraps = lyricsOnly || [.title, .subtitle, .label, .comment, .index].contains(row.kind)
        let height = wraps ? text.boundingRect(with: CGSize(width: w - 2 * m, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, context: nil).height
                           : font.lineHeight
        return (text, wraps ? w - 2 * m : 10_000, ceil(height) + gap)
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
        case .index: return (.systemFont(ofSize: 12), .black, 4)
        case .blank: return (mono(.regular), .black, 0)
        }
    }
}
