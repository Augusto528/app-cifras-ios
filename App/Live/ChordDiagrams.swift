import CifrasCore
import SwiftUI

/// Braço do violão: casas, cordas, bolinhas, pestana e cordas soltas ou abafadas (5.15).
struct GuitarDiagram: View {
    let voicing: GuitarVoicing
    var width: CGFloat = 150

    var body: some View {
        Canvas { ctx, size in
            let strings = 6, frets = 5
            let left = size.width * 0.14, top = size.height * 0.2
            let w = size.width - left * 1.4, h = size.height - top - 6
            let dx = w / CGFloat(strings - 1), dy = h / CGFloat(frets)
            let start = voicing.baseFret > 4 ? voicing.baseFret : 1
            let ink = Color.primary, k = size.width / 150

            for f in 0...frets {
                var p = Path(); p.move(to: CGPoint(x: left, y: top + dy * CGFloat(f))); p.addLine(to: CGPoint(x: left + w, y: top + dy * CGFloat(f)))
                ctx.stroke(p, with: .color(ink.opacity(f == 0 && start == 1 ? 1 : 0.5)), lineWidth: f == 0 && start == 1 ? 4 * k : 1)
            }
            for s in 0..<strings {
                var p = Path(); p.move(to: CGPoint(x: left + dx * CGFloat(s), y: top)); p.addLine(to: CGPoint(x: left + dx * CGFloat(s), y: top + h))
                ctx.stroke(p, with: .color(ink.opacity(0.6)), lineWidth: 1)
            }
            if start > 1 {
                ctx.draw(Text("\(start)ª").font(.system(size: 11 * k)), at: CGPoint(x: left * 0.4, y: top + dy / 2))
            }
            if let barre = voicing.barre, voicing.fretted.min().map({ $0 >= start }) == true {
                let row = voicing.fretted.min()! - start
                let rect = CGRect(x: left + dx * CGFloat(barre.lowerBound) - 5 * k, y: top + dy * (CGFloat(row) + 0.5) - 5 * k,
                                  width: dx * CGFloat(barre.upperBound - barre.lowerBound) + 10 * k, height: 10 * k)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 5 * k), with: .color(ink))
            }
            for (s, fret) in voicing.frets.enumerated() {
                let x = left + dx * CGFloat(s)
                if fret < 0 {
                    ctx.draw(Text("×").font(.system(size: 12 * k, weight: .bold)), at: CGPoint(x: x, y: top * 0.5))
                } else if fret == 0 {
                    let r = CGRect(x: x - 4 * k, y: top * 0.5 - 4 * k, width: 8 * k, height: 8 * k)
                    ctx.stroke(Path(ellipseIn: r), with: .color(ink), lineWidth: 1)
                } else {
                    let row = fret - start
                    guard row >= 0, row < frets else { continue }
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 6 * k, y: top + dy * (CGFloat(row) + 0.5) - 6 * k, width: 12 * k, height: 12 * k)), with: .color(ink))
                }
            }
        }
        .frame(width: width, height: width * 1.15)
    }
}

/// Teclado de duas oitavas (MIDI 48 a 71) com as notas do acorde marcadas; o baixo tem outra cor.
struct KeyboardDiagram: View {
    let voicing: KeyboardVoicing
    var width: CGFloat = 260

    var body: some View {
        Canvas { ctx, size in
            let whites = (48...71).filter { ![1, 3, 6, 8, 10].contains($0 % 12) }
            let kw = size.width / CGFloat(whites.count)
            let chosen = Set(voicing.notes), bass = voicing.bassNote
            func color(_ midi: Int, _ base: Color) -> Color {
                midi == bass ? Palette.orange : chosen.contains(midi) ? Color.blue.opacity(0.75) : base
            }
            for (i, midi) in whites.enumerated() {
                let rect = CGRect(x: CGFloat(i) * kw, y: 0, width: kw, height: size.height)
                ctx.fill(Path(rect), with: .color(color(midi, .white)))
                ctx.stroke(Path(rect), with: .color(.gray), lineWidth: 1)
            }
            for (i, midi) in whites.enumerated() where i + 1 < whites.count && [0, 2, 5, 7, 9].contains(midi % 12) {
                let rect = CGRect(x: CGFloat(i + 1) * kw - kw * 0.3, y: 0, width: kw * 0.6, height: size.height * 0.62)
                ctx.fill(Path(rect), with: .color(color(midi + 1, .black)))
            }
        }
        .frame(width: width, height: width * 0.4)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

/// Diagrama de um acorde: violão (vários desenhos, "1 de N") ou teclado.
struct ChordDiagramView: View {
    let symbol: String
    /// No dicionário: nome e desenho grandes, e as notas do acorde.
    var large = false
    @AppStorage(Prefs.instrument) private var instrument = "guitar"
    @State private var page = 0
    private static let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

    var body: some View {
        VStack(spacing: 10) {
            Text(symbol).font(large ? .system(size: 56, weight: .bold) : .title2.bold())
            Picker("Instrumento", selection: $instrument) {
                Text("Violão").tag("guitar"); Text("Teclado").tag("keyboard")
            }
            .pickerStyle(.segmented)
            if let formula = ChordFormulas.of(symbol) {
                if instrument == "guitar" {
                    let all = GuitarVoicer.voicings(formula)
                    if all.isEmpty {
                        Text("Não encontrei um desenho tocável para este acorde.").foregroundStyle(.secondary)
                    } else {
                        let i = min(page, all.count - 1)
                        GuitarDiagram(voicing: all[i], width: large ? 320 : 150)
                        HStack {
                            Button("Anterior", systemImage: "chevron.left") { page = max(0, i - 1) }.disabled(i == 0)
                            Text("\(i + 1) de \(all.count)").monospacedDigit()
                            Button("Próximo", systemImage: "chevron.right") { page = min(all.count - 1, i + 1) }.disabled(i + 1 >= all.count)
                        }
                        .labelStyle(.iconOnly)
                    }
                } else {
                    KeyboardDiagram(voicing: KeyboardVoicer.voicing(formula), width: large ? 340 : 260)
                }
                if large {
                    Text("Notas: " + KeyboardVoicer.voicing(formula).notes.map { Self.names[$0 % 12] }.uniqued().joined(separator: ", "))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Não reconheci este acorde.").foregroundStyle(.secondary)
            }
        }
        .padding()
        .onChange(of: symbol) { _, _ in page = 0 }
    }
}

/// Dicionário de acordes (4.9): monta o acorde numa grade de botões ou aceita um símbolo digitado.
struct ChordDictionaryScreen: View {
    @State private var builder = ChordBuilder()
    @State private var typed = ""
    @State private var showCalendar = false
    @State private var showSettings = false
    @State private var width: CGFloat = 0

    private static let roots = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    private var symbol: String { typed.isNotBlankUI ? typed.trimmingCharacters(in: .whitespaces) : builder.symbol }

    var body: some View {
        NavigationStack {
            ScrollView {
                // Tela larga: controles à esquerda, resultado à direita.
                let layout = width >= 840 ? AnyLayout(HStackLayout(alignment: .top, spacing: 32)) : AnyLayout(VStackLayout(spacing: 24))
                layout {
                    controls
                    ChordDiagramView(symbol: symbol, large: true).frame(maxWidth: .infinity)
                }
                .padding()
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle("Acordes")
            .toolbar { ToolbarItemGroup(placement: .primaryAction) { HomeButtons(calendar: $showCalendar, settings: $showSettings) } }
            .homeDestinations(calendar: $showCalendar, settings: $showSettings)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 16) {
            grid("Nota", columns: 6) {
                ForEach(Self.roots, id: \.self) { n in key(n, on: builder.root == n) { $0.root = n; $0 = $0.withBass($0.bass) } }
            }
            grid("Terça", columns: 2) { quality("Maior", .maior); quality("Menor", .menor) }
            grid("Intervalos", columns: 5) {
                key("6", on: builder.sixth) { $0 = $0.toggleSixth() }
                key("7", on: builder.seventh == .menor) { $0 = $0.toggleSeventh(.menor) }
                key("7M", on: builder.seventh == .maior) { $0 = $0.toggleSeventh(.maior) }
                key("9", on: builder.ninth == .justa) { $0 = $0.toggleNinth(.justa) }
                key("9-", on: builder.ninth == .bemol) { $0 = $0.toggleNinth(.bemol) }
                key("9+", on: builder.ninth == .sustenido) { $0 = $0.toggleNinth(.sustenido) }
                key("11", on: builder.eleventh == .justa) { $0 = $0.toggleEleventh(.justa) }
                key("11+", on: builder.eleventh == .sustenido) { $0 = $0.toggleEleventh(.sustenido) }
                key("13", on: builder.thirteenth == .justa) { $0 = $0.toggleThirteenth(.justa) }
                key("13-", on: builder.thirteenth == .bemol) { $0 = $0.toggleThirteenth(.bemol) }
            }
            grid("Outros", columns: 3) {
                quality("Diminuto", .diminuto); quality("Meio-dim.", .meioDiminuto); quality("Aumentado", .aumentado)
                quality("Suspenso", .sus4); quality("Sus2", .sus2)
            }
            Picker("Baixo", selection: Binding(get: { builder.bass }, set: { builder = builder.withBass($0); typed = "" })) {
                Text("O próprio acorde").tag(String?.none)
                ForEach(Self.roots, id: \.self) { Text("/" + $0).tag(String?.some($0)) }
            }
            TextField("Ou digite um acorde (Ex.: D7(9), G7M, F#m7(b5), D/F#)", text: $typed)
                .textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
        .frame(maxWidth: 520, alignment: .leading)
    }

    private func grid<C: View>(_ title: String, columns: Int, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) { content() }
        }
    }

    private func quality(_ title: String, _ q: ChordBuilder.Quality) -> some View {
        key(title, on: builder.quality == q) { $0 = $0.withQuality(q) }
    }

    private func key(_ title: String, on: Bool, _ change: @escaping (inout ChordBuilder) -> Void) -> some View {
        Button { change(&builder); typed = "" } label: {
            Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(on ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                .background(on ? AnyShapeStyle(.area) : AnyShapeStyle(.card), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] { var seen = Set<Element>(); return filter { seen.insert($0).inserted } }
}

/// Distribui os filhos em linhas, quebrando quando acaba a largura.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? 600, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, f) in arrange(bounds.width, subviews).frames.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        var frames: [CGRect] = []
        for s in subviews {
            var size = s.sizeThatFits(.unspecified)
            if size.width > width { size = s.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0 && x + size.width > width { x = 0; y += row + spacing; row = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing; row = max(row, size.height); maxX = max(maxX, x)
        }
        return (frames, CGSize(width: maxX, height: y + row))
    }
}
