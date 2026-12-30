import CifrasCore
import SwiftUI

/// Leitor de partitura (4.5): fundo cinza, 1 ou 2 páginas, zoom, recorte de margens, modo noturno,
/// virada de meia página, caneta por página e botão para a cifra ligada.
struct ScoreViewerView: View {
    let scoreId: String
    /// Dentro de uma fila (repertório ou pasta): posição e como ir para o item vizinho.
    var queueLabel: String?
    var canPrev = false
    var canNext = false
    var onGo: (Int) -> Void = { _ in }
    /// Aberta sozinha: volta à última página vista.
    var resume = true
    @Binding var stage: Bool

    @Environment(LibraryModel.self) private var library
    @AppStorage("score.night") private var night = false
    @AppStorage(Prefs.pedalHalfTurn) private var halfTurn = false

    @State private var page = 0
    @State private var halfPhase = 0
    @State private var controlsVisible = true
    @State private var pages: [Int: ScorePage] = [:]
    @State private var zoom: CGFloat = 1
    @State private var pinch: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var panStart: CGSize = .zero
    @State private var inking = false
    @State private var tool = InkTool.pen
    @State private var penColor = InkPalette.red
    @State private var live: [Int: [Double]] = [:]
    /// Última página desenhada: com duas lado a lado, desfazer e limpar valem para ela.
    @State private var drawnPage: Int?
    @State private var confirmClear = false
    @State private var linkedRoute: ViewerRoute?
    @State private var addToSetlist = false
    @State private var size = CGSize(width: 1000, height: 800)

    enum InkTool { case pen, highlighter, eraser }

    private var score: Score? { library.data.score(scoreId) }
    private var linked: [Song] { library.data.songs(linkedTo: scoreId) }
    private var perScreen: Int {
        ScoreLayout.pagesPerScreen(width: size.width, height: size.height, pageCount: score?.pageCount ?? 1)
    }
    private var useHalf: Bool { halfTurn && perScreen == 1 && !inking && (score?.pageCount ?? 1) > 1 }
    private var shownPages: [Int] {
        guard let score else { return [] }
        let start = ScoreLayout.spreadStart(page: page, perScreen: perScreen)
        return (start..<min(start + perScreen, score.pageCount)).map { $0 }
    }
    private var inkPage: Int { drawnPage.flatMap { shownPages.contains($0) ? $0 : nil } ?? shownPages.first { score?.ink.strokes($0).isEmpty == false } ?? page }
    private var crop: Bool { score?.cropMargins ?? false }

    var body: some View {
        Group {
            if let score { reader(score) } else {
                ContentUnavailableView("Partitura não encontrada", systemImage: "doc.richtext")
            }
        }
        .toolbar { if let score, !stage { toolbar(score) } }
        .sheet(isPresented: $addToSetlist) { AddToSetlistSheet(ids: [QueueId.score(scoreId)]) }
        .sheet(item: $linkedRoute) { route in
            NavigationStack { SongViewerView(route: route) }
        }
    }

    // MARK: Leitura

    private func reader(_ score: Score) -> some View {
        GeometryReader { geo in
            ZStack {
                Color(hex: 0x3A3A3A)
                content(score)
                    .scaleEffect(zoom * pinch)
                    .offset(pan)
                if !inking { tapZones(geo.size) }
            }
            .clipped()
            .gesture(zoomGesture, isEnabled: !inking)
            .gesture(panGesture, isEnabled: !inking)
            .onAppear { size = geo.size }
            .onChange(of: geo.size) { _, new in size = new }
        }
        .overlay(alignment: .topLeading) {
            if stage {
                Button("Sair", systemImage: "xmark.circle.fill") { stage = false }
                    .buttonStyle(.borderedProminent).padding()
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !stage || controlsVisible { VStack(spacing: 0) { if inking { inkBar(score) }; controls(score) } }
        }
        .pedalKeys(handlePedal)
        .task(id: scoreId) {
            page = resume ? score.resumePage : 0
            halfPhase = 0
            library.adjustScore(scoreId) { $0.markPlayed(at: LibraryModel.nowMs) }
            StageSync.shared.publish(stageMessage(score))
        }
        .task(id: renderKey(score)) { await render(score) }
        .onChange(of: page) { _, new in
            StageSync.shared.publish(stageMessage(score))
            zoom = 1; pan = .zero; panStart = .zero
            if resume || queueLabel != nil { library.adjustScore(scoreId) { $0.lastPage = new } }
        }
    }

    private func stageMessage(_ score: Score) -> StageMessage {
        StageMessage(title: score.title, artist: score.artist, scoreTitle: score.title, page: page, position: queueLabel)
    }

    private func renderKey(_ score: Score) -> String {
        "\(scoreId)|\(shownPages)|\(halfPhase)|\(crop)|\(Int(size.width))"
    }

    private func render(_ score: Score) async {
        var wanted = Set(shownPages)
        if useHalf, page + 1 < score.pageCount { wanted.insert(page + 1) }
        let scale = UIScreen.main.scale
        let width = Int(size.width / CGFloat(perScreen) * scale * 1.5)
        for p in wanted {
            if let img = await ScoreImages.page(library.pdfURL(scoreId), id: scoreId, index: p, width: width, crop: crop) {
                // Já virou de novo: quem cuida das páginas é a leitura seguinte.
                if Task.isCancelled { return }
                pages[p] = img
            }
        }
        if Task.isCancelled { return }
        pages = pages.filter { wanted.contains($0.key) }
        // Deixa as vizinhas prontas no cache, para virar sem esperar.
        for p in [(wanted.max() ?? 0) + 1, (wanted.min() ?? 0) - 1] where (0..<score.pageCount).contains(p) && !Task.isCancelled {
            _ = await ScoreImages.page(library.pdfURL(scoreId), id: scoreId, index: p, width: width, crop: crop)
        }
    }

    @ViewBuilder private func content(_ score: Score) -> some View {
        if useHalf { halfContent(score) } else {
            HStack(spacing: 6) {
                ForEach(shownPages, id: \.self) { p in pageView(p, score: score) }
            }
            .padding(6)
        }
    }

    /// Meia página: em cima a página seguinte (depois de virar a metade), embaixo a atual.
    private func halfContent(_ score: Score) -> some View {
        let w = size.width - 12, h = size.height - 12
        let topIndex = page + halfPhase
        return VStack(spacing: 0) {
            pageView(topIndex, score: score).frame(width: w, height: h)
                .frame(height: h / 2, alignment: .top).clipped()
            pageView(page, score: score).frame(width: w, height: h)
                .frame(height: h / 2, alignment: .bottom).clipped()
        }
        .padding(6)
    }

    @ViewBuilder private func pageView(_ index: Int, score: Score) -> some View {
        if let p = pages[index] {
            ScorePageView(page: p, night: night, strokes: score.ink.strokes(index),
                          live: live[index], liveColor: liveColor, liveWidth: liveWidth, liveHighlighter: tool == .highlighter,
                          inking: inking, onDraw: { handleDraw(index, $0, $1, score: score) })
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var liveColor: Color { Color(argb: tool == .highlighter ? InkPalette.yellow : penColor) }
    private var liveWidth: Double { tool == .highlighter ? 0.9 : 0.12 }

    // MARK: Gestos

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { pinch = $0.magnification }
            .onEnded { v in
                zoom = min(max(zoom * v.magnification, 1), 4); pinch = 1
                if zoom == 1 { pan = .zero; panStart = .zero }
            }
    }

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { if zoom > 1 { pan = CGSize(width: panStart.width + $0.translation.width, height: panStart.height + $0.translation.height) } }
            .onEnded { v in
                if zoom > 1 { panStart = pan; return }
                guard abs(v.translation.width) > 120, abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
                turn(v.translation.width < 0)
            }
    }

    /// Toque nos 20% das laterais vira a página; no meio mostra ou esconde os controles (modo palco).
    private func tapZones(_ s: CGSize) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: s.width * 0.2).contentShape(Rectangle()).onTapGesture { turn(false) }
            Color.clear.contentShape(Rectangle()).onTapGesture { if stage { controlsVisible.toggle() } }
            Color.clear.frame(width: s.width * 0.2).contentShape(Rectangle()).onTapGesture { turn(true) }
        }
        .allowsHitTesting(zoom == 1)
    }

    private func turn(_ forward: Bool) {
        guard let score else { return }
        if useHalf {
            if forward {
                if halfPhase == 0, page + 1 < score.pageCount { halfPhase = 1; return }
                if halfPhase == 1 { page += 1; halfPhase = 0; return }
            } else {
                if halfPhase == 1 { halfPhase = 0; return }
                if page > 0 { page -= 1; halfPhase = 1; return }
            }
        } else {
            let next = ScoreLayout.turn(page: page, forward: forward, perScreen: perScreen, pageCount: score.pageCount)
            if next != ScoreLayout.spreadStart(page: page, perScreen: perScreen) { page = next; halfPhase = 0; return }
        }
        // Fim (ou início) da partitura: passa para o item vizinho da fila.
        if forward ? canNext : canPrev { onGo(forward ? 1 : -1) }
    }

    private func handlePedal(_ action: PedalAction) {
        switch action {
        case .nextPage: turn(true)
        case .prevPage: turn(false)
        case .nextSong: if canNext { onGo(1) }
        case .prevSong: if canPrev { onGo(-1) }
        case .toggleLinked: if let s = linked.first { linkedRoute = ViewerRoute(songIds: [s.id]) }
        case .toggleScroll, .none: break
        }
    }

    // MARK: Barras

    @ToolbarContentBuilder
    private func toolbar(_ score: Score) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if !linked.isEmpty {
                if linked.count == 1 {
                    Button("Cifra", systemImage: "music.note.list") { linkedRoute = ViewerRoute(songIds: [linked[0].id]) }
                } else {
                    Menu("Cifra", systemImage: "music.note.list") {
                        ForEach(linked) { s in Button(s.title) { linkedRoute = ViewerRoute(songIds: [s.id]) } }
                    }
                }
            }
            Button("Modo palco", systemImage: "rectangle.expand.vertical") { inking = false; stage = true }
            Button("Favorita", systemImage: score.isFavorite ? "star.fill" : "star") {
                library.adjustScore(scoreId) { $0.isFavorite.toggle() }
            }
            Button("Adicionar ao repertório", systemImage: "list.bullet.rectangle") { addToSetlist = true }
            Button("Anotar", systemImage: inking ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle") { inking.toggle() }
        }
    }

    private func controls(_ score: Score) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                if let queueLabel {
                    Button("Item anterior", systemImage: "backward.end") { onGo(-1) }.disabled(!canPrev)
                    Text(queueLabel).monospacedDigit()
                    Button("Próximo item", systemImage: "forward.end") { onGo(1) }.disabled(!canNext)
                    Divider().frame(height: 24)
                }
                Button("Página anterior", systemImage: "chevron.left") { turn(false) }
                Text(pageLabel(score)).monospacedDigit()
                Button("Próxima página", systemImage: "chevron.right") { turn(true) }
                Divider().frame(height: 24)
                Button("Recortar margens", systemImage: crop ? "crop.rotate" : "crop") {
                    library.adjustScore(scoreId) { $0.cropMargins.toggle() }
                }
                .tint(crop ? Palette.orange : nil)
                Button("Modo noturno", systemImage: night ? "moon.fill" : "moon") { night.toggle() }
                    .tint(night ? Palette.orange : nil)
                Button("Meia página", systemImage: halfTurn ? "rectangle.tophalf.filled" : "rectangle.tophalf.inset.filled") { halfTurn.toggle(); halfPhase = 0 }
                    .tint(halfTurn ? Palette.orange : nil)
                if zoom > 1 { Button("Zoom 100%", systemImage: "arrow.down.right.and.arrow.up.left") { zoom = 1; pan = .zero; panStart = .zero } }
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            .padding(.horizontal, 20).padding(.vertical, 10)
        }
        .background(.bar)
    }

    private func pageLabel(_ score: Score) -> String {
        let shown = shownPages
        guard let first = shown.first, let last = shown.last else { return "" }
        return (first == last ? "\(first + 1)" : "\(first + 1)–\(last + 1)") + " de \(score.pageCount)"
    }

    // MARK: Tinta

    private func inkBar(_ score: Score) -> some View {
        HStack(spacing: 16) {
            toolButton(.pen, "Caneta", "pencil.tip")
            toolButton(.highlighter, "Marca-texto", "highlighter")
            toolButton(.eraser, "Borracha", "eraser")
            Divider().frame(height: 24)
            ForEach([InkPalette.red, InkPalette.blue, InkPalette.black], id: \.self) { c in
                Button { penColor = c; tool = .pen } label: {
                    Circle().fill(Color(argb: c)).frame(width: 26, height: 26)
                        .overlay(Circle().stroke(Color.white, lineWidth: penColor == c && tool == .pen ? 3 : 0))
                        .overlay(Circle().stroke(Color.secondary, lineWidth: 1))
                }
            }
            Divider().frame(height: 24)
            Button("Desfazer", systemImage: "arrow.uturn.backward") { undo(score) }
                .disabled(score.ink.strokes(inkPage).isEmpty)
            Button("Limpar a página", systemImage: "trash") { confirmClear = true }
                .disabled(score.ink.strokes(inkPage).isEmpty)
            Spacer()
            Button("Pronto") { inking = false }.buttonStyle(.borderedProminent)
        }
        .labelStyle(.iconOnly)
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(.bar)
        .confirmationDialog("Apagar as anotações da página \(inkPage + 1)?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Limpar", role: .destructive) { setStrokes([], page: inkPage) }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func toolButton(_ t: InkTool, _ label: String, _ icon: String) -> some View {
        Button(label, systemImage: icon) { tool = t }
            .tint(tool == t ? Palette.orange : nil)
            .buttonStyle(.bordered)
    }

    /// `points` em pixels da página mostrada; `done` quando o dedo ou a caneta sobe.
    private func handleDraw(_ index: Int, _ points: [Double], _ done: Bool, score: Score) {
        if tool == .eraser {
            let strokes = score.ink.strokes(index)
            live[index] = nil
            let kept = strokes.filter { stroke in
                !stride(from: 0, to: stroke.points.count - 1, by: 2).contains { i in
                    stride(from: 0, to: points.count - 1, by: 2).contains { j in
                        let dx = stroke.points[i] - points[j], dy = stroke.points[i + 1] - points[j + 1]
                        return dx * dx + dy * dy < 0.6 * 0.6
                    }
                }
            }
            if kept.count != strokes.count { setStrokes(kept, page: index) }
            return
        }
        if !done { live[index] = points; return }
        live[index] = nil
        drawnPage = index
        guard points.count >= 2 else { return }
        let stroke = InkStroke(color: tool == .highlighter ? InkPalette.yellow : penColor,
                               width: liveWidth, points: points, highlighter: tool == .highlighter)
        setStrokes(score.ink.strokes(index) + [stroke], page: index)
    }

    private func setStrokes(_ strokes: [InkStroke], page index: Int) {
        library.adjustScore(scoreId) { $0.ink = $0.ink.with(index, strokes); $0.updatedAt = LibraryModel.nowMs }
    }

    private func undo(_ score: Score) {
        let target = inkPage
        var strokes = score.ink.strokes(target)
        guard !strokes.isEmpty else { return }
        strokes.removeLast()
        setStrokes(strokes, page: target)
    }
}

/// Cores da caneta (ARGB, como no backup).
enum InkPalette {
    static let red: Int64 = 0xFFD32F2F
    static let blue: Int64 = 0xFF1565C0
    static let black: Int64 = 0xFF111111
    static let yellow: Int64 = 0xFFFFEB3B
}

/// Uma página: a imagem, a tinta guardada e o que está sendo desenhado agora.
/// A tinta fica em 1/40 da largura da página inteira, mesmo com as margens recortadas.
struct ScorePageView: View {
    let page: ScorePage
    let night: Bool
    let strokes: [InkStroke]
    let live: [Double]?
    let liveColor: Color
    let liveWidth: Double
    let liveHighlighter: Bool
    let inking: Bool
    /// Pontos em unidades da página (1/40 da largura) e se terminou.
    let onDraw: ([Double], Bool) -> Void

    @State private var current: [Double] = []

    var body: some View {
        Image(uiImage: page.image)
            .resizable()
            .scaledToFit()
            .inverted(night)
            .overlay { GeometryReader { geo in ink(geo.size) } }
    }

    /// Passa da posição na imagem mostrada para a unidade da página inteira.
    private func mapping(_ size: CGSize) -> (scale: Double, ox: Double, oy: Double) {
        let visibleW = page.crop.right - page.crop.left
        let fullW = size.width / max(visibleW, 0.01)
        return (fullW / 40, -page.crop.left * fullW, -page.crop.top * fullW * page.aspect)
    }

    private func ink(_ size: CGSize) -> some View {
        let m = mapping(size)
        return Canvas { ctx, _ in
            for s in strokes { draw(&ctx, s.points, Color(argb: s.color), s.width, s.highlighter, m) }
            if let live, !live.isEmpty { draw(&ctx, live, liveColor, liveWidth, liveHighlighter, m) }
        }
        .allowsHitTesting(inking)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                current += [(v.location.x - m.ox) / m.scale, (v.location.y - m.oy) / m.scale]
                onDraw(current, false)
            }
            .onEnded { _ in
                let points = current
                current = []
                onDraw(points, true)
            }, isEnabled: inking)
    }

    private func draw(_ ctx: inout GraphicsContext, _ pts: [Double], _ color: Color, _ width: Double, _ highlighter: Bool,
                      _ m: (scale: Double, ox: Double, oy: Double)) {
        guard pts.count >= 2 else { return }
        var path = Path()
        path.move(to: CGPoint(x: m.ox + pts[0] * m.scale, y: m.oy + pts[1] * m.scale))
        if pts.count == 2 { path.addLine(to: CGPoint(x: m.ox + pts[0] * m.scale + 0.1, y: m.oy + pts[1] * m.scale)) }
        for i in stride(from: 2, to: pts.count - 1, by: 2) {
            path.addLine(to: CGPoint(x: m.ox + pts[i] * m.scale, y: m.oy + pts[i + 1] * m.scale))
        }
        ctx.stroke(path, with: .color(highlighter ? color.opacity(0.4) : color),
                   style: StrokeStyle(lineWidth: max(width * m.scale, 1), lineCap: .round, lineJoin: .round))
    }
}

private extension View {
    @ViewBuilder func inverted(_ on: Bool) -> some View { if on { self.colorInvert() } else { self } }
}
