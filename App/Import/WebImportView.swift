import CifrasCore
import SwiftUI
import WebKit

/// Navegador interno (4.7): abre o site e, em "Importar esta cifra", lê o texto da página que está na tela.
struct WebImportView: View {
    let startURL: URL
    var onText: (String, URL?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var web = WebHolder()
    @State private var message: String?

    var body: some View {
        NavigationStack {
            WebRepresentable(holder: web, url: startURL)
                .navigationTitle("Navegador")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button("Voltar", systemImage: "chevron.left") { web.view.goBack() }
                        Button("Importar esta cifra", systemImage: "square.and.arrow.down") { grab() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .alert("Importar", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                    Button("OK") { message = nil }
                } message: { Text(message ?? "") }
        }
    }

    private func grab() {
        let page = web.view.url
        Task {
            if let text = await web.read(page.flatMap { SongLink($0.absoluteString) }?.site ?? .generic) {
                onText(text, page)
                dismiss()
            } else {
                message = "Não encontrei uma cifra nesta página. Abra a página da cifra e tente de novo."
            }
        }
    }
}

@MainActor
final class WebHolder: NSObject, WKNavigationDelegate {
    let view: WKWebView = {
        let config = WKWebViewConfiguration()
        // Página completa, como no computador: a versão de celular pode mostrar só um pedaço da cifra.
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        return WKWebView(frame: .zero, configuration: config)
    }()

    override init() {
        super.init()
        view.navigationDelegate = self
    }

    /// Só páginas da web: links que abririam outros apps são ignorados.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        ["http", "https", "about", "blob", "data"].contains(action.request.url?.scheme?.lowercased() ?? "") ? .allow : .cancel
    }

    /// Texto da cifra da página aberta, com o leitor do site; nulo se não houver cifra.
    func read(_ site: SongSite) async -> String? {
        let raw = await withCheckedContinuation { (done: CheckedContinuation<String?, Never>) in
            view.evaluateJavaScript(site.pageScript) { result, _ in done.resume(returning: result as? String) }
        }
        return PageTextExtractor.toImportText(raw)
    }
}

/// Lê um link num navegador que não aparece (mas fica preso à tela, senão o iOS pausa a página).
struct LinkReader: View {
    let link: SongLink
    let onRead: (String?) -> Void
    @State private var web = WebHolder()

    var body: some View {
        Group {
            if let url = URL(string: link.pageUrl) { WebRepresentable(holder: web, url: url) }
        }
        .frame(width: 1024, height: 768).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true)
        .task {
            let text = await read()
            if !Task.isCancelled { onRead(text) }
        }
    }

    /// A página pode estar montando ou passando por uma verificação: tenta a cada 1,5 s, por até 30 s.
    private func read() async -> String? {
        let deadline = ContinuousClock.now + .seconds(30)
        try? await Task.sleep(for: .milliseconds(300))
        while web.view.isLoading, ContinuousClock.now < deadline, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        try? await Task.sleep(for: .milliseconds(800))
        while !Task.isCancelled {
            if let text = await web.read(link.site) { return text }
            if ContinuousClock.now >= deadline { break }
            try? await Task.sleep(for: .milliseconds(1500))
        }
        return nil
    }
}

private struct WebRepresentable: UIViewRepresentable {
    let holder: WebHolder
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        holder.view.allowsBackForwardNavigationGestures = true
        holder.view.load(URLRequest(url: url))
        return holder.view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
