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
        web.view.evaluateJavaScript(PageTextExtractor.script) { result, _ in
            let raw = result as? String
            if let text = PageTextExtractor.toImportText(raw) {
                onText(text, page)
                dismiss()
            } else {
                message = "Não encontrei uma cifra nesta página. Abra a página da cifra e tente de novo."
            }
        }
    }
}

@MainActor
final class WebHolder {
    let view: WKWebView = {
        let config = WKWebViewConfiguration()
        // Página completa, como no computador: a versão de celular pode mostrar só um pedaço da cifra.
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        return WKWebView(frame: .zero, configuration: config)
    }()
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
