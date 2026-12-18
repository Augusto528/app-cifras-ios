import CifrasCore
import SwiftUI

/// Tela de teste da etapa 0/1: cola uma cifra e testa transposição, capo, graus e colunas.
/// Vai ser substituída pela biblioteca e pelo leitor na etapa 3.
struct DemoView: View {
    @Environment(LibraryModel.self) private var library
    /// Música aberta da biblioteca; salvar atualiza ela em vez de criar outra.
    @State private var current: Song?
    @State private var showLibrary = false
    @State private var saving = false
    @State private var title = ""
    @State private var artist = ""
    @State private var saveError: String?
    @State private var text = DemoView.sample
    @State private var steps = 0
    @State private var playCapo = 0
    @State private var columns = 1
    @State private var fontSize: CGFloat = 18
    @State private var degrees = false
    @State private var editing = false

    private var parsed: ParsedChordSheet { ChordSheetTextParser.parse(text) }

    var body: some View {
        let p = parsed
        let display = KeyDisplay(originalKey: p.key, content: p.content, capo: p.capo ?? 0,
                                 steps: steps, playCapo: playCapo, preference: .auto)
        NavigationStack {
            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(info(display, capo: p.capo ?? 0))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    ChordSheetView(
                        content: display.shownContent(p.content, preference: .auto, degrees: degrees),
                        fontSize: fontSize,
                        columns: columns
                    )
                }
                .padding(24)
            }
            .navigationTitle(current?.title ?? "Cifras")
            .toolbar {
                ToolbarItemGroup(placement: .bottomBar) { controls(display) }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Biblioteca", systemImage: "music.note.list") { showLibrary = true }
                    Button("Salvar", systemImage: "square.and.arrow.down") { startSaving() }
                    Button("Colar cifra", systemImage: "doc.on.clipboard") { editing = true }
                }
            }
            .sheet(isPresented: $showLibrary) {
                LibraryView { song in load(song) }
            }
            .alert("Salvar na biblioteca", isPresented: $saving) {
                TextField("Título", text: $title)
                TextField("Artista", text: $artist)
                Button("Salvar") { save() }
                Button("Cancelar", role: .cancel) {}
            }
            .alert("Não foi possível salvar", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK") { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
            .sheet(isPresented: $editing) {
                NavigationStack {
                    TextEditor(text: $text)
                        .font(.system(size: 16, design: .monospaced))
                        .padding()
                        .navigationTitle("Texto da cifra")
                        .toolbar {
                            Button("Nova cifra") { text = ""; current = nil }
                            Button("Pronto") { editing = false; steps = 0 }
                        }
                }
            }
        }
    }

    @ViewBuilder
    private func controls(_ display: KeyDisplay) -> some View {
        Button("−½", action: { steps = Transposer.normalizeSteps(steps - 1) })
        Text(display.displayedKey.map { "Tom \($0)" + (steps == 0 ? "" : " (\(steps > 0 ? "+" : "")\(steps))") } ?? "Sem tom")
            .monospacedDigit()
        Button("+½", action: { steps = Transposer.normalizeSteps(steps + 1) })
        Spacer()
        Menu("Capo \(playCapo)") {
            ForEach(0...12, id: \.self) { c in Button("Capo \(c)") { playCapo = c } }
        }
        Picker("Colunas", selection: $columns) {
            ForEach(1...3, id: \.self) { Text("\($0) col.").tag($0) }
        }
        .pickerStyle(.segmented)
        .frame(width: 210)
        Toggle("Graus", isOn: $degrees).fixedSize()
        Spacer()
        Button("A−", action: { fontSize = max(12, fontSize - 2) })
        Button("A+", action: { fontSize = min(40, fontSize + 2) })
    }

    private func startSaving() {
        let draft = TextImporter.import(text)
        title = current?.title ?? draft.title
        artist = current?.artist ?? draft.artist
        saving = true
    }

    private func save() {
        let p = parsed
        var song = current ?? Song(title: "")
        song.title = title.trimmingCharacters(in: .whitespaces).isEmpty ? "Sem título" : title
        song.artist = artist
        song.originalKey = p.key
        song.capo = p.capo ?? 0
        song.tuning = p.tuning
        song.content = p.content
        song.transposeSteps = steps
        song.playCapo = playCapo == song.capo ? nil : playCapo
        do {
            try library.save(song)
            current = library.data.songs.first { $0.id == song.id }
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func load(_ song: Song) {
        var header = song.originalKey.map { "Tom: \($0)\n" } ?? ""
        if song.capo > 0 { header += "Capo: \(song.capo)\n" }
        text = header + "\n" + ChordSheetFormatter.format(song.content)
        current = song
        steps = song.transposeSteps
        playCapo = song.effectivePlayCapo
    }

    private func info(_ d: KeyDisplay, capo: Int) -> String {
        var parts: [String] = []
        if let key = d.displayedKey { parts.append("Tom: \(key)") }
        if playCapo > 0, let shape = d.shapeKey { parts.append("Capo \(playCapo)ª (formas de \(shape))") }
        if capo > 0 { parts.append("cifra escrita com capo \(capo)") }
        return parts.joined(separator: " · ")
    }

    /// Cifra de exemplo com letra inventada, só para testar.
    static let sample = """
    Tom: G

    [Intro] G  D/F#  Em7  C(9)

    [Primeira Parte]
    G              D/F#
    Quando a manhã chegar
               Em7         C(9)
    Vou cantar de novo uma canção
    G                D/F#
    Toda a terra vai ouvir
          Am7            D4  D
    O som que nasce da gratidão

    [Refrão]
    C(9)       D        Em7
    Canto, canto, canto alto
    C(9)          D           G
    Tudo o que respira louvará
    C(9)       D        Em7   D/F#
    Canto, canto, canto alto
       C(9)        D4  D   G
    Até o dia em que o sol nascer

    [Final] C(9)  D  G
    """
}
