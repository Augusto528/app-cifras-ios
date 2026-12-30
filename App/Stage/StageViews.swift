import CifrasCore
import SwiftUI

/// "Palco sincronizado" (4.11): conduzir com este aparelho ou seguir outro na mesma rede.
struct StageSyncSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var invalid = false
    private var sync: StageSync { .shared }

    var body: some View {
        NavigationStack {
            Form {
                Section("Conduzir") {
                    if sync.role == .leading {
                        Label("\(sync.followers) aparelho(s) seguindo", systemImage: "wifi")
                        if let a = sync.address {
                            Text("Se o outro aparelho não achar este sozinho, digite lá: \(a)").font(.callout).textSelection(.enabled)
                        }
                        Button("Parar de conduzir", role: .destructive) { sync.stop() }
                    } else {
                        Button("Conduzir com este aparelho", systemImage: "dot.radiowaves.left.and.right") { sync.startLeading() }
                    }
                }
                Section("Seguir outro aparelho") {
                    if sync.leaders.isEmpty { Text("Nenhum aparelho conduzindo nesta rede.").foregroundStyle(.secondary) }
                    ForEach(sync.leaders) { l in
                        Button(l.name, systemImage: "iphone.radiowaves.left.and.right") { sync.follow(l); dismiss() }
                    }
                    HStack {
                        TextField("Ou digite o endereço: 192.168.0.12:41234", text: $typed)
                            .keyboardType(.numbersAndPunctuation).autocorrectionDisabled()
                        Button("Seguir") { invalid = !sync.follow(address: typed); if !invalid { dismiss() } }
                            .disabled(typed.isEmpty)
                    }
                    if invalid { Text("Use o formato 192.168.0.12:41234.").font(.caption).foregroundStyle(.red) }
                }
                if let status = sync.status { Section { Text(status).foregroundStyle(.secondary) } }
                Section {
                    Text("Funciona só na mesma rede Wi-Fi, sem internet, e é compatível com o app Android. Quem segue vê a mesma música, no tom de quem conduz, rolando junto. Na primeira vez o iPad pede permissão para usar a rede local.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Palco sincronizado")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto") { dismiss() } } }
            .onAppear { sync.startDiscovery() }
            .onDisappear { sync.stopDiscovery() }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Tela de quem segue (FollowStage): mostra o que o outro aparelho mostra.
struct FollowStageView: View {
    @Environment(LibraryModel.self) private var library
    @AppStorage(Prefs.fontSize) private var fontSize = 18.0
    @State private var position = ScrollPosition(edge: .top)
    @State private var maxOffset: CGFloat = 0
    private var sync: StageSync { .shared }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text(sync.received?.title ?? "Palco sincronizado").font(.title2.bold())
                    Text([sync.received?.artist, sync.received?.position].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    if let key = sync.received?.key { Text(key).font(.largeTitle.bold()).foregroundStyle(.area) }
                    if let info = sync.received?.info { Text(info).font(.callout) }
                }
                Button("Parar de seguir", systemImage: "xmark.circle.fill") { sync.stop() }
                    .buttonStyle(.borderedProminent).padding(.leading)
            }
            .padding()
            if let status = sync.status { Text(status).font(.callout).foregroundStyle(.secondary).padding(.bottom, 6) }
            Divider()
            if let m = sync.received { content(m) } else {
                ContentUnavailableView("Este aparelho está seguindo outro.", systemImage: "wifi",
                                       description: Text("Aguardando a primeira música…"))
            }
        }
        .keepAwake()
    }

    private func follow(_ scroll: Double) { position.scrollTo(y: CGFloat(min(max(scroll, 0), 1)) * maxOffset) }

    @ViewBuilder private func content(_ m: StageMessage) -> some View {
        if let sheet = m.content {
            ScrollView([.vertical, .horizontal]) {
                ChordSheetView(content: sheet, fontSize: fontSize + 4, columns: 1).padding(24)
                Color.clear.frame(height: 300)
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { max($0.contentSize.height - $0.containerSize.height, 0) } action: { _, new in
                // Também ao receber a música: quem entra no meio já vai para o ponto certo.
                maxOffset = new; follow(m.scroll)
            }
            .onChange(of: m.scroll) { _, v in follow(v) }
        } else if let title = m.scoreTitle {
            if let score = library.data.scores.first(where: { TextNormalizer.normalize($0.title) == TextNormalizer.normalize(title) }) {
                FollowScorePage(score: score, page: m.page ?? 0)
            } else {
                ContentUnavailableView(title, systemImage: "doc.richtext",
                                       description: Text("Página \((m.page ?? 0) + 1). Esta partitura não está neste aparelho."))
            }
        }
    }
}

private struct FollowScorePage: View {
    let score: Score
    let page: Int
    @Environment(LibraryModel.self) private var library
    @State private var image: ScorePage?

    var body: some View {
        ZStack {
            Color(hex: 0x3A3A3A)
            if let image { Image(uiImage: image.image).resizable().scaledToFit().padding(6) } else { ProgressView() }
        }
        .task(id: "\(score.id)|\(page)") {
            let index = min(max(page, 0), max(score.pageCount - 1, 0))
            image = await ScoreImages.page(library.pdfURL(score.id), id: score.id, index: index, width: 1800, crop: score.cropMargins)
        }
    }
}
