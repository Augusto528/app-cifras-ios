import CifrasCore
import SwiftUI

/// Leitor de cifra (4.4): tom, capo, graus, colunas, partes recolhidas, rolagem automática,
/// modo palco e troca de música na fila (pasta ou repertório).
struct ChordTarget: Identifiable { let id: String }

struct SongViewerView: View {
    let route: ViewerRoute

    @Environment(LibraryModel.self) private var library
    @AppStorage(Prefs.fontSize) private var fontSize = 18.0
    @AppStorage(Prefs.columns) private var columns = 1
    @AppStorage(Prefs.accidental) private var accidentalRaw = AccidentalPreference.auto.rawValue
    @AppStorage(Prefs.degrees) private var degrees = false
    @AppStorage(Prefs.lyricsOnly) private var lyricsOnly = false
    @AppStorage(Prefs.scrollLevel) private var scrollLevel = 8.0
    @AppStorage(Prefs.pedalTurn) private var turnPercent = 85
    @AppStorage(Prefs.chordStrip) private var chordStrip = false

    @State private var index: Int
    @State private var collapsed = Set<Int>()
    @State private var running = false
    @State private var stage = false
    @State private var controlsVisible = true
    @State private var position = ScrollPosition(edge: .top)
    @State private var metrics = ScrollMetrics()
    @State private var editing: Song?
    @State private var chordTarget: ChordTarget?
    @State private var showMetronome = false
    @State private var rehearsal = false
    @State private var scoreRoute: ViewerRoute?
    @State private var linkingScore: Song?
    /// Versão escolhida para a posição da fila (a fila em si não muda).
    @State private var swapped: [Int: String] = [:]
    @State private var sheet: SongSheet?
    @State private var inking = false
    @State private var inkTool = InkToolKind.pen
    @State private var inkColor = InkPalette.red

    enum SongSheet: Identifiable {
        case versions, history, events, export, stage
        var id: Self { self }
    }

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
    /// Item do repertório que está sendo tocado (nulo fora de repertório).
    private var item: SetlistItem? {
        guard let id = route.setlistId, route.itemIndexes.indices.contains(index) else { return nil }
        return library.data.setlist(id)?.items[safe: route.itemIndexes[index]]
    }
    private func steps(_ song: Song) -> Int { item?.transposeSteps ?? song.transposeSteps }
    private func capo(_ song: Song) -> Int { item?.playCapo ?? song.effectivePlayCapo }

    /// Muda tom/capo no item do repertório, ou na música quando não há repertório.
    private func adjust(_ song: Song, steps newSteps: Int? = nil, capo newCapo: Int? = nil, reset: Bool = false) {
        if let id = route.setlistId, route.itemIndexes.indices.contains(index) {
            let i = route.itemIndexes[index]
            try? library.update { d in
                d.updateSetlist(id, now: LibraryModel.nowMs) { s in
                    guard s.items.indices.contains(i) else { return }
                    if reset { s.items[i].transposeSteps = nil; s.items[i].playCapo = nil }
                    if let newSteps { s.items[i].transposeSteps = newSteps }
                    if let newCapo { s.items[i].playCapo = newCapo }
                }
            }
        } else {
            library.adjust(song.id) {
                if reset { $0.transposeSteps = 0; $0.playCapo = nil }
                if let newSteps { $0.transposeSteps = newSteps }
                if let newCapo { $0.playCapo = newCapo == $0.capo ? nil : newCapo }
            }
        }
    }

    private var song: Song? { route.songIds.indices.contains(index) ? library.song(swapped[index] ?? route.songIds[index]) : nil }

    /// A entrada atual da fila é uma partitura (`score:<id>`).
    private var scoreEntry: String? { route.songIds.indices.contains(index) ? QueueId.scoreId(route.songIds[index]) : nil }

    var body: some View {
        Group {
            if let sid = scoreEntry {
                ScoreViewerView(scoreId: sid,
                                queueLabel: route.songIds.count > 1 ? queueLabel : nil,
                                canPrev: index > 0, canNext: index + 1 < route.songIds.count,
                                onGo: { go($0) }, resume: route.setlistId == nil && route.songIds.count == 1,
                                stage: $stage)
                    .id(sid)
            } else if let song { viewer(song) } else {
                ContentUnavailableView("Música não encontrada", systemImage: "music.note")
            }
        }
        .navigationTitle(scoreEntry.flatMap { library.data.score($0)?.title } ?? song?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(stage ? .hidden : .visible, for: .navigationBar)
        .toolbar(stage ? .hidden : .visible, for: .tabBar)
        .statusBarHidden(stage)
        .toolbar { if let song, !stage { toolbar(song) } }
        .sheet(item: $editing) { SongEditorView(original: $0) }
        .sheet(item: $chordTarget) { ChordDiagramView(symbol: $0.id).presentationDetents([.medium]) }
        .sheet(isPresented: $rehearsal) { if let song { RehearsalPanel(song: song) } }
        .sheet(item: $scoreRoute) { route in NavigationStack { SongViewerView(route: route) } }
        .sheet(item: $linkingScore) { ScorePickerSheet(song: $0) }
        .sheet(item: $sheet) { which in
            if let song {
                switch which {
                case .versions:
                    VersionsSheet(songId: song.id, inSetlist: route.setlistId != nil) { pick(song, $0) }
                case .history: HistorySheet(song: song)
                case .events: EventsSheet(songId: song.id)
                case .export: exportSheet(song)
                case .stage: StageSyncSheet()
                }
            }
        }
        .onChange(of: running || stage) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; running = false }
    }

    // MARK: Conteúdo

    private func viewer(_ song: Song) -> some View {
        let display = KeyDisplay(originalKey: song.originalKey, content: song.content, capo: song.capo,
                                 steps: steps(song), playCapo: capo(song), preference: preference)
        var shown = display.shownContent(song.content, preference: preference, degrees: degrees)
        if lyricsOnly { shown = shown.lyricsOnly }
        let content = SectionFolding.fold(SectionFolding.keyed(shown), collapsed: collapsed)
        let size = stage ? fontSize + 4 : fontSize

        return ScrollView([.vertical, .horizontal]) {
            VStack(alignment: .leading, spacing: 12) {
                if chordStrip && !stage { chordStripView(content) }
                if stage { stageHeader(song, display) } else {
                    if let note = item?.note, !note.isEmpty {
                        Text(note).font(.callout.bold()).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(AreaStyle(role: .accent).opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                    }
                    if !song.notes.isEmpty {
                        Text(song.notes).italic().foregroundStyle(.area)
                    }
                    Text(info(song, display)).font(.callout).foregroundStyle(.secondary)
                }
                ChordSheetView(content: content, fontSize: size, columns: columns,
                               collapsed: collapsed, onToggle: { key in
                    if collapsed.contains(key) { collapsed.remove(key) } else { collapsed.insert(key) }
                    saveCollapsed()
                })
                .overlay {
                    SongInkLayer(strokes: song.ink.strokes(columns), unit: size, inking: inking, tool: inkTool,
                                 color: inkColor) { setInk(song, $0) }
                }
                if index + 1 < route.songIds.count, let next = library.song(route.songIds[index + 1]) {
                    Divider()
                    Button { go(1) } label: { Label("A seguir: \(next.title)", systemImage: "forward.fill") }
                }
                Color.clear.frame(height: metrics.viewport * 0.5)
            }
            .padding(24)
        }
        .scrollPosition($position)
        .scrollDisabled(inking)
        .onScrollGeometryChange(for: ScrollMetrics.self) { g in
            ScrollMetrics(offset: g.contentOffset.y,
                          maxOffset: max(g.contentSize.height - g.containerSize.height, 0),
                          viewport: g.containerSize.height)
        } action: { _, new in metrics = new }
        .simultaneousGesture(swipe)
        .overlay { if stage { stageTapZones } }
        .pedalKeys(handlePedal)
        .overlay(alignment: .topLeading) {
            if stage { Button("Sair", systemImage: "xmark.circle.fill") { stage = false }
                .buttonStyle(.borderedProminent).padding() }
        }
        .safeAreaInset(edge: .bottom) {
            if !stage || controlsVisible {
                VStack(spacing: 0) {
                    if inking {
                        SongInkBar(tool: $inkTool, color: $inkColor, canUndo: !song.ink.strokes(columns).isEmpty,
                                   onUndo: { setInk(song, Array(song.ink.strokes(columns).dropLast())) },
                                   onClear: { setInk(song, []) }, onDone: { inking = false })
                    }
                    controls(song, display)
                }
            }
        }
        .task(id: running) { await autoScroll(song) }
        .task(id: song.id) {
            collapsed = Set(item?.collapsed ?? [])
            position.scrollTo(edge: .top)
            library.adjust(song.id) { $0.markPlayed(at: LibraryModel.nowMs) }
        }
        .onChange(of: pulse(song)) { _, _ in StageSync.shared.publish(stageMessage(song)) }
        .onAppear { StageSync.shared.publish(stageMessage(song)) }
    }

    private func chordStripView(_ content: SongContent) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(SongChords.of(content), id: \.self) { c in
                    Button { chordTarget = ChordTarget(id: c) } label: {
                        Text(c).font(.callout.bold()).padding(.horizontal, 10).padding(.vertical, 4)
                            .background(AreaStyle(role: .accent).opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func stageHeader(_ song: Song, _ d: KeyDisplay) -> some View {
        VStack(alignment: .leading) {
            Text(song.title).font(.title.bold())
            Text(song.artist).foregroundStyle(.secondary)
            Text(info(song, d)).font(.title3.bold()).foregroundStyle(.area)
        }
    }

    private func info(_ song: Song, _ d: KeyDisplay) -> String {
        var parts: [String] = []
        if let k = d.displayedKey {
            parts.append("Tom: \(k)" + (steps(song) != 0 && song.originalKey != nil ? " (original \(song.originalKey!))" : ""))
        }
        if capo(song) > 0 {
            parts.append("Capo \(capo(song))ª" + (d.shapeKey.map { " (formas de \($0))" } ?? ""))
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
            if let sid = song.scoreId, library.data.score(sid) != nil {
                Button("Partitura", systemImage: "doc.richtext") { scoreRoute = ViewerRoute(songIds: [QueueId.score(sid)]) }
            }
            if StageSync.shared.role == .leading {
                Button("Conduzindo o palco", systemImage: "wifi") { sheet = .stage }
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
                Button("Anotar à mão", systemImage: "pencil.tip.crop.circle") { inking = true }
                Button("Versões", systemImage: "square.on.square") { sheet = .versions }
                Button("Ligar a uma partitura", systemImage: "link") { linkingScore = song }
                Button("Histórico de edições", systemImage: "clock.arrow.circlepath") { sheet = .history }
                Button("Em quais eventos foi tocada", systemImage: "calendar") { sheet = .events }
                Button("Exportar PDF", systemImage: "arrow.down.doc") { sheet = .export }
                Button("Palco sincronizado", systemImage: "wifi") { sheet = .stage }
                Button("Voltar ao tom e capo salvos") { adjust(song, reset: true) }
            }
        }
    }

    private func controls(_ song: Song, _ d: KeyDisplay) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                if route.songIds.count > 1 {
                    Button("Anterior", systemImage: "chevron.left") { go(-1) }.disabled(index == 0)
                    Text(queueLabel).monospacedDigit()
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
                Menu("Capo \(capo(song))") {
                    ForEach(0...12, id: \.self) { c in
                        Button(c == 0 ? "Sem capo" : "Capo \(c)ª casa") { adjust(song, capo: c) }
                    }
                }
                Divider().frame(height: 24)
                Button("Metrônomo", systemImage: MetronomeEngine.shared.running ? "metronome.fill" : "metronome") { showMetronome = true }
                    .popover(isPresented: $showMetronome) { MetronomePanel(song: song) }
                Button("Ensaio", systemImage: "headphones.circle") { rehearsal = true }
                Button("Faixa de acordes", systemImage: "guitars") { chordStrip.toggle() }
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
        let current = steps(song)
        return Menu(current == 0 ? label : "\(label) (\(current > 0 ? "+" : "")\(current))") {
            if let original = song.originalKey, Transposer.parseKey(original) != nil {
                ForEach(-6..<6, id: \.self) { n in
                    let name = Transposer.transposeKey(original, steps: n, preference: preference) ?? original
                    Button(name + (n == 0 ? " (original)" : "")) { adjust(song, steps: n) }
                }
            }
            Button("Voltar ao original") { adjust(song, steps: 0) }
        }
    }

    private func transpose(_ song: Song, _ delta: Int) {
        adjust(song, steps: Transposer.normalizeSteps(steps(song) + delta))
    }

    // MARK: Gestos e rolagem

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30).onEnded { v in
            guard route.songIds.count > 1, abs(v.translation.width) > 140,
                  abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
            go(v.translation.width < 0 ? 1 : -1)
        }
    }

    private func saveCollapsed() {
        guard let id = route.setlistId, route.itemIndexes.indices.contains(index) else { return }
        let i = route.itemIndexes[index], list = collapsed.sorted()
        try? library.update { d in
            d.updateSetlist(id, now: LibraryModel.nowMs) { s in if s.items.indices.contains(i) { s.items[i].collapsed = list } }
        }
    }

    private func setInk(_ song: Song, _ strokes: [InkStroke]) {
        let key = columns
        library.adjust(song.id) { $0.ink = $0.ink.with(key, strokes) }
    }

    /// Escolheu uma versão: vale para esta posição; em repertório, o item passa a apontar para ela.
    private func pick(_ current: Song, _ id: String) {
        guard id != current.id else { return }
        if let setlistId = route.setlistId, route.itemIndexes.indices.contains(index) {
            try? library.update { $0.chooseVersion(setlist: setlistId, item: route.itemIndexes[index], songId: id, now: LibraryModel.nowMs) }
        }
        swapped[index] = id
    }

    /// Muda quando algo que quem segue precisa ver muda: música, tom, capo e rolagem (de 1 em 1%).
    private func pulse(_ song: Song) -> String {
        let progress = metrics.maxOffset > 0 ? Int(metrics.offset / metrics.maxOffset * 100) : 0
        return "\(song.id)|\(song.updatedAt)|\(steps(song))|\(capo(song))|\(progress)"
    }

    private func stageMessage(_ song: Song) -> StageMessage {
        let display = KeyDisplay(originalKey: song.originalKey, content: song.content, capo: song.capo,
                                 steps: steps(song), playCapo: capo(song), preference: preference)
        return StageMessage(title: song.title, artist: song.artist, key: display.displayedKey,
                            info: capo(song) > 0 ? "Capo \(capo(song))" : nil,
                            content: display.shownContent(song.content, preference: preference, degrees: false),
                            scroll: metrics.maxOffset > 0 ? Double(min(max(metrics.offset / metrics.maxOffset, 0), 1)) : 0,
                            position: route.songIds.count > 1 ? queueLabel : nil)
    }

    private func exportSheet(_ song: Song) -> some View {
        let display = KeyDisplay(originalKey: song.originalKey, content: song.content, capo: song.capo,
                                 steps: steps(song), playCapo: capo(song), preference: preference)
        let info = info(song, display), preference = preference
        let score = song.scoreId.flatMap(library.data.score)?.id
        return ExportSheet(fileName: song.title, hasScores: score != nil) { lyrics, scores in
            [.rows(ExportLayout.rows(title: song.title, artist: song.artist, info: info,
                                     shown: display.shownContent(song.content, preference: preference, degrees: false), lyricsOnly: lyrics))]
                + (scores ? [score].compactMap { $0 }.map(ExportPart.score) : [])
        }
    }

    private var queueLabel: String {
        (route.setlistId.flatMap { library.data.setlist($0)?.name }.map { $0 + " · " } ?? "")
            + "\(index + 1) de \(route.songIds.count)"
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

    /// Ação de um botão do pedal (Configurações → Pedal).
    private func handlePedal(_ action: PedalAction) {
        switch action {
        case .nextPage: page(1)
        case .prevPage: page(-1)
        case .nextSong: go(1)
        case .prevSong: go(-1)
        case .toggleScroll: running.toggle()
        case .toggleLinked:
            if let sid = song?.scoreId, library.data.score(sid) != nil { scoreRoute = ViewerRoute(songIds: [QueueId.score(sid)]) }
        case .none: break
        }
    }

    private func page(_ direction: CGFloat) {
        let y = min(max(metrics.offset + direction * metrics.viewport * CGFloat(turnPercent) / 100, 0), metrics.maxOffset)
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
