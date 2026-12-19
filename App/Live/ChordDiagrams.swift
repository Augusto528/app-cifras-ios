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
            let ink = Color.primary

            for f in 0...frets {
                var p = Path(); p.move(to: CGPoint(x: left, y: top + dy * CGFloat(f))); p.addLine(to: CGPoint(x: left + w, y: top + dy * CGFloat(f)))
                ctx.stroke(p, with: .color(ink.opacity(f == 0 && start == 1 ? 1 : 0.5)), lineWidth: f == 0 && start == 1 ? 4 : 1)
            }
            for s in 0..<strings {
                var p = Path(); p.move(to: CGPoint(x: left + dx * CGFloat(s), y: top)); p.addLine(to: CGPoint(x: left + dx * CGFloat(s), y: top + h))
                ctx.stroke(p, with: .color(ink.opacity(0.6)), lineWidth: 1)
            }
            if start > 1 {
                ctx.draw(Text("\(start)ª").font(.caption2), at: CGPoint(x: left * 0.4, y: top + dy / 2))
            }
            if let barre = voicing.barre, voicing.fretted.min().map({ $0 >= start }) == true {
                let row = voicing.fretted.min()! - start
                let rect = CGRect(x: left + dx * CGFloat(barre.lowerBound) - 5, y: top + dy * (CGFloat(row) + 0.5) - 5,
                                  width: dx * CGFloat(barre.upperBound - barre.lowerBound) + 10, height: 10)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(ink))
            }
            for (s, fret) in voicing.frets.enumerated() {
                let x = left + dx * CGFloat(s)
                if fret < 0 {
                    ctx.draw(Text("×").font(.caption.bold()), at: CGPoint(x: x, y: top * 0.5))
                } else if fret == 0 {
                    let r = CGRect(x: x - 4, y: top * 0.5 - 4, width: 8, height: 8)
                    ctx.stroke(Path(ellipseIn: r), with: .color(ink), lineWidth: 1)
                } else {
                    let row = fret - start
                    guard row >= 0, row < frets else { continue }
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 6, y: top + dy * (CGFloat(row) + 0.5) - 6, width: 12, height: 12)), with: .color(ink))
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
    @AppStorage(Prefs.instrument) private var instrument = "guitar"
    @State private var page = 0

    var body: some View {
        VStack(spacing: 10) {
            Text(symbol).font(.title2.bold())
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
                        GuitarDiagram(voicing: all[i])
                        HStack {
                            Button("Anterior", systemImage: "chevron.left") { page = max(0, i - 1) }.disabled(i == 0)
                            Text("\(i + 1) de \(all.count)").monospacedDigit()
                            Button("Próximo", systemImage: "chevron.right") { page = min(all.count - 1, i + 1) }.disabled(i + 1 >= all.count)
                        }
                        .labelStyle(.iconOnly)
                    }
                } else {
                    KeyboardDiagram(voicing: KeyboardVoicer.voicing(formula))
                }
            } else {
                Text("Não reconheci este acorde.").foregroundStyle(.secondary)
            }
        }
        .padding()
        .onChange(of: symbol) { _, _ in page = 0 }
    }
}

/// Dicionário de acordes (4.9): monta o acorde por chips ou aceita um símbolo digitado.
struct ChordDictionaryScreen: View {
    @State private var builder = ChordBuilder()
    @State private var typed = ""

    private static let roots = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    private var symbol: String { typed.isNotBlankUI ? typed.trimmingCharacters(in: .whitespaces) : builder.symbol }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("Ou digite um acorde (Ex.: D7(9), G7M, F#m7(b5), D/F#)", text: $typed)
                        .textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
                    group("Nota") { chips(Self.roots, selected: builder.root) { builder.root = $0; builder = builder.withBass(builder.bass); typed = "" } }
                    group("Tipo") {
                        ForEach(ChordBuilder.Quality.allCases, id: \.self) { q in
                            toggle(Self.name(q), on: builder.quality == q) { builder = builder.withQuality(q); typed = "" }
                        }
                    }
                    group("Extensões") {
                        toggle("7", on: builder.seventh == .menor) { builder = builder.toggleSeventh(.menor); typed = "" }
                        toggle("7M", on: builder.seventh == .maior) { builder = builder.toggleSeventh(.maior); typed = "" }
                        toggle("6", on: builder.sixth) { builder = builder.toggleSixth(); typed = "" }
                        toggle("9", on: builder.ninth == .justa) { builder = builder.toggleNinth(.justa); typed = "" }
                        toggle("9-", on: builder.ninth == .bemol) { builder = builder.toggleNinth(.bemol); typed = "" }
                        toggle("9+", on: builder.ninth == .sustenido) { builder = builder.toggleNinth(.sustenido); typed = "" }
                        toggle("11", on: builder.eleventh == .justa) { builder = builder.toggleEleventh(.justa); typed = "" }
                        toggle("13", on: builder.thirteenth == .justa) { builder = builder.toggleThirteenth(.justa); typed = "" }
                    }
                    group("Baixo") {
                        toggle("O próprio acorde", on: builder.bass == nil) { builder = builder.withBass(nil); typed = "" }
                        ForEach(Self.roots, id: \.self) { n in
                            toggle("/" + n, on: builder.bass == n) { builder = builder.withBass(n); typed = "" }
                        }
                    }
                    ChordDiagramView(symbol: symbol).frame(maxWidth: .infinity)
                }
                .padding()
            }
            .navigationTitle("Acordes")
        }
    }

    private static func name(_ q: ChordBuilder.Quality) -> String {
        switch q {
        case .maior: "Maior"; case .menor: "Menor"; case .diminuto: "Diminuto"; case .meioDiminuto: "Meio-dim."
        case .aumentado: "Aumentado"; case .sus4: "Sus4"; case .sus2: "Sus2"
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            FlowLayout(spacing: 8) { content() }
        }
    }

    private func chips(_ names: [String], selected: String, _ pick: @escaping (String) -> Void) -> some View {
        ForEach(names, id: \.self) { n in toggle(n, on: n == selected) { pick(n) } }
    }

    private func toggle(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).padding(.horizontal, 12).padding(.vertical, 6)
                .background(on ? Palette.orange : Color.secondary.opacity(0.15), in: Capsule())
                .foregroundStyle(on ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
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
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += row + spacing; row = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing; row = max(row, size.height); maxX = max(maxX, x)
        }
        return (frames, CGSize(width: maxX, height: y + row))
    }
}
