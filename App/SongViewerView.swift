import CifrasCore
import SwiftUI

/// Leitor de cifra (4.4): tom, capo, graus, colunas, partes recolhidas, rolagem automática,
/// modo palco e troca de música na fila (pasta ou repertório).
struct SongViewerView: View {
    let route: ViewerRoute

    @Environment(LibraryModel.self) private var library
    @AppStorage(Prefs.fontSize) private var fontSize = 18.0
    @AppStorage(Prefs.columns) private var columns = 1
    @AppStorage(Prefs.accidental) private var accidentalRaw = AccidentalPreference.auto.rawValue
    @AppStorage(Prefs.degrees) private var degrees = false
    @AppStorage(Prefs.lyricsOnly) private var lyricsOnly = false
    @AppStorage(Prefs.scrollLevel) private var scrollLevel = 8.0

    @State private var index: Int
    @State private var collapsed = Set<Int>()
    @State private var running = false
    @State private var stage = false
    @State private var controlsVisible = true
    @State private var position = ScrollPosition(edge: .top)
    @State private var metrics = ScrollMetrics()
    @State private var editing: Song?

    struct ScrollMetrics: Equatable {
        var offset: CGFloat = 0
        var maxOffset: CGFloat = 0
        var viewport: CGFloat = 0
    }

    init(route: ViewerRoute) {
        self.route = route
        _index = State(initialValue: min(max(route.index, 0), max(route.songIds.count - 1, 0)))
    }

    private var preference: AccidentalPreference { AccidentalPreference(rawValue: accidentalRaw) ?? .auto }
    private var song: Song? { route.songIds.indices.contains(index) ? library.song(route.songIds[index]) : nil }

    var body: some View {
        Group {
            if let song { viewer(song) } else {
                ContentUnavailableView("Música não encontrada", systemImage: "music.note")
            }
        }
        .navigationTitle(song?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(stage ? .hidden : .visible, for: .navigationBar)
        .toolbar(stage ? .hidden : .visible, for: .tabBar)
        .statusBarHidden(stage)
        .toolbar { if let song, !stage { toolbar(song) } }
        .sheet(item: $editing) { SongEditorView(original: $0) }
        .onChange(of: running || stage) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; running = false }
    }

    // MARK: Conteúdo

    private func viewer(_ song: Song) -> some View {
        let display = KeyDisplay(originalKey: song.originalKey, content: song.content, capo: song.capo,
                                 steps: song.transposeSteps, playCapo: song.effectivePlayCapo, preference: preference)
        var shown = display.shownContent(song.content, preference: preference, degrees: degrees)
        if lyricsOnly { shown = shown.lyricsOnly }
        let content = SectionFolding.fold(SectionFolding.keyed(shown), collapsed: collapsed)
        let size = stage ? fontSize + 4 : fontSize

        return ScrollView([.vertical, .horizontal]) {
            VStack(alignment: .leading, spacing: 12) {
                if stage { stageHeader(song, display) } else {
                    if !song.notes.isEmpty {
                        Text(song.notes).italic().foregroundStyle(Palette.orange)
                    }
                    Text(info(song, display)).font(.callout).foregroundStyle(.secondary)
                }
                ChordSheetView(content: content, fontSize: size, columns: columns,
                               collapsed: collapsed, onToggle: { key in
                    if collapsed.contains(key) { collapsed.remove(key) } else { collapsed.insert(key) }
                })
                if index + 1 < route.songIds.count, let next = library.song(route.songIds[index + 1]) {
                    Divider()
                    Button { go(1) } label: { Label("A seguir: \(next.title)", systemImage: "forward.fill") }
                }
                Color.clear.frame(height: metrics.viewport * 0.5)
            }
            .padding(24)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: ScrollMetrics.self) { g in
            ScrollMetrics(offset: g.contentOffset.y,
                          maxOffset: max(g.contentSize.height - g.containerSize.height, 0),
                          viewport: g.containerSize.height)
        } action: { _, new in metrics = new }
        .simultaneousGesture(swipe)
        .overlay { if stage { stageTapZones } }
        .overlay(alignment: .topLeading) {
            if stage { Button("Sair", systemImage: "xmark.circle.fill") { stage = false }
                .buttonStyle(.borderedProminent).padding() }
        }
        .safeAreaInset(edge: .bottom) { if !stage || controlsVisible { controls(song, display) } }
        .task(id: running) { await autoScroll(song) }
        .task(id: song.id) {
            collapsed = []
            position.scrollTo(edge: .top)
            library.adjust(song.id) { $0.markPlayed(at: LibraryModel.nowMs) }
        }
    }

    private func stageHeader(_ song: Song, _ d: KeyDisplay) -> some View {
        VStack(alignment: .leading) {
            Text(song.title).font(.title.bold())
            Text(song.artist).foregroundStyle(.secondary)
            Text(info(song, d)).font(.title3.bold()).foregroundStyle(Palette.orange)
        }
    }

    private func info(_ song: Song, _ d: KeyDisplay) -> String {
        var parts: [String] = []
        if let k = d.displayedKey {
            parts.append("Tom: \(k)" + (song.transposeSteps != 0 && song.originalKey != nil ? " (original \(song.originalKey!))" : ""))
        }
        if song.effectivePlayCapo > 0 {
            parts.append("Capo \(song.effectivePlayCapo)ª" + (d.shapeKey.map { " (formas de \($0))" } ?? ""))
        } else if song.capo > 0 {
            parts.append("cifra escrita com capo \(song.capo)")
        }
        if let t = song.tuning, !t.isEmpty { parts.append("Afinação: \(t)") }
        return parts.joined(separator: " · ")
    }

    // MARK: Barras

    @ToolbarContentBuilder
    private func toolbar(_ song: Song) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if let url = song.listenUrl.flatMap(URL.init(string:)) {
                Link(destination: url) { Image(systemName: "headphones") }
            }
            Button("Modo palco", systemImage: "rectangle.expand.vertical") { stage = true }
            Button("Favorita", systemImage: song.isFavorite ? "star.fill" : "star") {
                library.adjust(song.id) { $0.isFavorite.toggle() }
            }
            Button("Editar", systemImage: "pencil") { editing = song }
            Menu("Mais", systemImage: "ellipsis.circle") {
                Toggle("Mostrar graus", isOn: $degrees)
                Toggle("Só a letra", isOn: $lyricsOnly)
                Picker("Colunas", selection: $columns) {
                    ForEach(1...3, id: \.self) { Text("\($0) coluna(s)").tag($0) }
                }
                Button("Voltar ao tom e capo originais") {
                    library.adjust(song.id) { $0.transposeSteps = 0; $0.playCapo = nil }
                }
            }
        }
    }

    private func controls(_ song: Song, _ d: KeyDisplay) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                if route.songIds.count > 1 {
                    Button("Anterior", systemImage: "chevron.left") { go(-1) }.disabled(index == 0)
                    Text("\(index + 1) de \(route.songIds.count)").monospacedDigit()
                    Button("Próxima", systemImage: "chevron.right") { go(1) }.disabled(index + 1 >= route.songIds.count)
                    Divider().frame(height: 24)
                }
                Button(running ? "Pausar" : "Rolar", systemImage: running ? "pause.fill" : "play.fill") { running.toggle() }
                    .buttonStyle(.borderedProminent)
                if let duration = song.durationSeconds {
                    Label(formatDuration(duration), systemImage: "timer")
                } else {
                    Button("Mais devagar", systemImage: "minus") { scrollLevel = max(1, scrollLevel - 1) }
                    Text("\(Int(scrollLevel))").monospacedDigit()
                    Button("Mais rápido", systemImage: "plus") { scrollLevel = min(20, scrollLevel + 1) }
                }
                Divider().frame(height: 24)
                Button("Meio tom abaixo", systemImage: "minus.circle") { transpose(song, -1) }
                keyMenu(song, d)
                Button("Meio tom acima", systemImage: "plus.circle") { transpose(song, 1) }
                Menu("Capo \(song.effectivePlayCapo)") {
                    ForEach(0...12, id: \.self) { c in
                        Button(c == 0 ? "Sem capo" : "Capo \(c)ª casa") {
                            library.adjust(song.id) { $0.playCapo = c == $0.capo ? nil : c }
                        }
                    }
                }
                Divider().frame(height: 24)
                Button("Diminuir fonte", systemImage: "textformat.size.smaller") { fontSize = max(12, fontSize - 2) }
                Button("Aumentar fonte", systemImage: "textformat.size.larger") { fontSize = min(40, fontSize + 2) }
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            .padding(.horizontal, 20).padding(.vertical, 10)
        }
        .background(.bar)
    }

    private func keyMenu(_ song: Song, _ d: KeyDisplay) -> some View {
        let label = d.displayedKey.map { "Tom \($0)" } ?? "Sem tom"
        let steps = song.transposeSteps
        return Menu(steps == 0 ? label : "\(label) (\(steps > 0 ? "+" : "")\(steps))") {
            if let original = song.originalKey, Transposer.parseKey(original) != nil {
                ForEach(-6..<6, id: \.self) { steps in
                    let name = Transposer.transposeKey(original, steps: steps, preference: preference) ?? original
                    Button(name + (steps == 0 ? " (original)" : "")) {
                        library.adjust(song.id) { $0.transposeSteps = steps }
                    }
                }
            }
            Button("Voltar ao original") { library.adjust(song.id) { $0.transposeSteps = 0 } }
        }
    }

    private func transpose(_ song: Song, _ delta: Int) {
        library.adjust(song.id) { $0.transposeSteps = Transposer.normalizeSteps($0.transposeSteps + delta) }
    }

    // MARK: Gestos e rolagem

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30).onEnded { v in
            guard route.songIds.count > 1, abs(v.translation.width) > 140,
                  abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
            go(v.translation.width < 0 ? 1 : -1)
        }
    }

    private func go(_ delta: Int) {
        let next = index + delta
        guard route.songIds.indices.contains(next) else { return }
        running = false
        index = next
    }

    /// Toque nos 20% da esquerda/direita vira a página; no meio mostra ou esconde os controles.
    private var stageTapZones: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                Color.clear.frame(width: geo.size.width * 0.2).contentShape(Rectangle())
                    .onTapGesture { page(-1) }
                Color.clear.contentShape(Rectangle()).onTapGesture { controlsVisible.toggle() }
                Color.clear.frame(width: geo.size.width * 0.2).contentShape(Rectangle())
                    .onTapGesture { page(1) }
            }
        }
    }

    private func page(_ direction: CGFloat) {
        let y = min(max(metrics.offset + direction * metrics.viewport * 0.85, 0), metrics.maxOffset)
        withAnimation { position.scrollTo(y: y) }
    }

    /// Rola quadro a quadro; com a duração da música, anda o necessário para chegar ao fim nesse tempo.
    private func autoScroll(_ song: Song) async {
        guard running else { return }
        if metrics.offset >= metrics.maxOffset - 1 { running = false; return }
        var last = ContinuousClock.now
        var pending: CGFloat = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            let now = ContinuousClock.now
            let seconds = CGFloat((now - last) / .seconds(1))
            last = now
            let speed = song.durationSeconds.map { metrics.maxOffset / CGFloat($0) } ?? CGFloat(scrollLevel * 6)
            pending += speed * seconds
            if pending >= 1 {
                let step = pending.rounded(.down)
                pending -= step
                position.scrollTo(y: min(metrics.offset + step, metrics.maxOffset))
            }
            if metrics.offset >= metrics.maxOffset - 1 { running = false; break }
        }
    }
}
