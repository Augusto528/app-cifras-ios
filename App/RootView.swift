import SwiftUI
import UniformTypeIdentifiers

/// As quatro abas do app (4.1): Cifras, Partituras, Repertórios e Acordes, cada uma com a sua cor.
struct RootView: View {
    @Environment(LibraryModel.self) private var library
    @AppStorage(Prefs.theme) private var theme = "system"
    @AppStorage(Prefs.colorSongs) private var colorSongs = ""
    @AppStorage(Prefs.colorScores) private var colorScores = ""
    @AppStorage(Prefs.colorSetlists) private var colorSetlists = ""
    @AppStorage(Prefs.colorSystem) private var colorSystem = ""
    @State private var restoreURL: URL?
    @State private var importText: IncomingText?
    @State private var notice: String?
    @State private var unused = false
    @State private var landscape = false

    struct IncomingText: Identifiable { let id = UUID(); let text: String }

    private func tint(_ pref: String) -> Color { Color(pref: pref) ?? Palette.orange }

    var body: some View {
        TabView {
            Tab("Cifras", systemImage: "music.note.list") { LibraryScreen().area(tint(colorSongs)) }
            Tab("Partituras", systemImage: "doc.richtext") { ScoresScreen().area(tint(colorScores)) }
            Tab("Repertórios", systemImage: "list.bullet.rectangle") { SetlistsScreen().area(tint(colorSetlists)) }
            Tab("Acordes", systemImage: "guitars") { ChordDictionaryScreen().area(tint(colorSystem)) }
        }
        // iPad deitado: menu lateral. Em pé e no iPhone, a barra de abas.
        .tabViewStyle(.sidebarAdaptable)
        .defaultAdaptableTabBarPlacement(landscape ? .sidebar : .tabBar)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 840 && $0.size.width > $0.size.height } action: { landscape = $0 }
        .fullScreenCover(isPresented: Binding(get: { StageSync.shared.role == .following }, set: { _ in })) { FollowStageView() }
        .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
        .onOpenURL(perform: open)
        .restoreFlow(importing: $unused, incoming: $restoreURL)
        .sheet(item: $importText) { ImportView(folderId: nil, initialText: $0.text) }
        .alert("Cifras", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK") {}
        } message: { Text(notice ?? "") }
    }

    /// Arquivo aberto "com Cifras" (Arquivos, AirDrop, e-mail): PDF vira partitura, .zip/.json é backup ou
    /// repertório recebido, texto abre a importação de cifra.
    private func open(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        switch url.pathExtension.lowercased() {
        case "pdf":
            do { notice = "Partitura \"\(try library.importScore(from: url).title)\" adicionada." }
            catch { notice = error.localizedDescription }
        case "zip", "json":
            restoreURL = url
        case "txt", "text":
            if let text = try? String(contentsOf: url, encoding: .utf8) { importText = IncomingText(text: text) }
            else { notice = "Não consegui ler o texto deste arquivo." }
        default:
            notice = "A Cifras não abre arquivos .\(url.pathExtension)."
        }
    }
}
