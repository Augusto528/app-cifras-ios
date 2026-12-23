import Foundation

/// Lê o texto da página que o usuário abriu no navegador do app, quando ele pede.
/// Equivale a selecionar e copiar a cifra: usa só o que já está na tela.
public enum PageTextExtractor {
    /// Executado na página aberta (WKWebView). Devolve um JSON com título, artista, tom, os blocos
    /// `<pre>`, o texto visível e o vídeo do YouTube. Mesmo script do app Android.
    public static let script = makeScript()

    /// Script com os seletores de um site: `title`, `artist` e `key` são lidos como texto e `pre` indica
    /// os blocos da cifra. Sem seletor ("") o campo fica vazio.
    static func makeScript(title: String = "h1", artist: String = "h2", key: String = "#cifra_tom", pre: String = "pre") -> String { #"""
(function() {
  function txt(sel) { var e = sel ? document.querySelector(sel) : null; return e ? e.innerText : ''; }
  var SKIP = /^(SCRIPT|STYLE|IFRAME|INS|BUTTON|ASIDE|NAV|FOOTER|HEADER|FORM|IMG|SVG|VIDEO|NOSCRIPT|FIGURE|DIV|SECTION|UL|OL|LI|TABLE|DIALOG|TEMPLATE)$/;
  var AD = /(^|[\s_-])(ad|ads|adv|anuncio|banner|publicidade|sponsor)([\s_-]|$)/i;
  function clean(node) {
    var out = '';
    for (var i = 0; i < node.childNodes.length; i++) {
      var n = node.childNodes[i];
      if (n.nodeType === 3) { out += n.nodeValue; continue; }
      if (n.nodeType !== 1) continue;
      var tag = n.tagName.toUpperCase();
      if (tag === 'BR') { out += '\n'; continue; }
      var cls = (typeof n.className === 'string' ? n.className : '') + ' ' + (n.id || '');
      if (SKIP.test(tag) || AD.test(cls)) continue;
      out += clean(n);
    }
    return out;
  }
  // Vídeo do YouTube que a página mostra junto com a cifra (para o botão "Ouvir").
  function findVideo() {
    var re = /(?:youtube(?:-nocookie)?\.com\/(?:embed\/|watch\?v=|v\/|shorts\/)|youtu\.be\/)([A-Za-z0-9_-]{11})/;
    var found = '';
    document.querySelectorAll('iframe, a[href], [data-src], [data-video-id], [data-youtube-id]').forEach(function(e) {
      if (found) return;
      var attrs = [e.getAttribute('src'), e.getAttribute('href'), e.getAttribute('data-src')];
      for (var i = 0; i < attrs.length; i++) {
        var m = attrs[i] ? re.exec(attrs[i]) : null;
        if (m) { found = m[1]; return; }
      }
      var id = e.getAttribute('data-video-id') || e.getAttribute('data-youtube-id');
      if (id && /^[A-Za-z0-9_-]{11}(?![A-Za-z0-9_-])/.test(id)) found = id;
    });
    if (!found) {
      var m2 = re.exec(document.documentElement.innerHTML);
      if (m2) found = m2[1];
    }
    return found;
  }
  var pres = [], rawPres = [];
  document.querySelectorAll('\#(pre)').forEach(function(p) { pres.push(clean(p)); rawPres.push(p.innerText); });
  return JSON.stringify({
    url: location.href,
    title: txt('\#(title)'),
    artist: txt('\#(artist)'),
    key: txt('\#(key)'),
    pres: pres,
    rawPres: rawPres,
    pre: pres.join('\n'),
    video: findVideo(),
    body: document.body ? document.body.innerText : ''
  });
})()
"""# }

    static let keyRegex = Rx(#"(?i)\btom\s*:?\s*([A-G][#b♯♭]?m?)\b"#)
    /// Propaganda do site no lugar do artista ("Mais praticidade no app do Cifra Club"); o artista vem então do link.
    static let promo = Rx(#"(?i)\bapp\b.*\bcifra club\b"#)
    static let videoId = Rx(#"^[A-Za-z0-9_-]{11}$"#)

    /// Converte o resultado do script (o JSON que ele devolve) em texto para o importador, ou nulo
    /// se não houver cifra. Aceita também o JSON entre aspas, como o Android recebia.
    public static func toImportText(_ rawResult: String?) -> String? {
        guard let raw = rawResult, raw.isNotBlank, raw != "null", var data = raw.data(using: .utf8) else { return nil }
        if let inner = try? JSONDecoder().decode(String.self, from: data), let d = inner.data(using: .utf8) { data = d }
        guard let page = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        func field(_ name: String) -> String { ((page[name] as? String) ?? "").trimmed }
        // Vários <pre>: fica só com os que têm acordes, na ordem da página.
        func blocks(_ name: String) -> [String] { ((page[name] as? [Any]) ?? []).compactMap { $0 as? String }.filter(hasChords) }
        // A leitura limpa é a preferida; a renderizada fica de reserva. Se a limpa perdeu muito texto
        // (o site pôs a cifra dentro de elementos que ela descarta), vale a renderizada, que é a página inteira.
        var pres = blocks("pres")
        let rendered = blocks("rawPres")
        let size = { (b: [String]) in b.reduce(0) { $0 + $1.trimmed.count } }
        if pres.isEmpty || size(rendered) * 10 > size(pres) * 13 { pres = rendered.isEmpty ? pres : rendered }
        let pre = pres.isEmpty ? field("pre") : pres.map(\.trimmedEnd).joined(separator: "\n\n")
        let artist = field("artist")
        return build(title: field("title"), artist: promo.containsMatch(in: artist) ? "" : artist, keyText: field("key"),
                     pre: pre.trimming(["\n"]), body: field("body"), video: field("video"))
    }

    public static func build(title: String, artist: String, keyText: String, pre: String, body: String, video: String = "") -> String? {
        let listen = videoId.matches(video) ? "https://www.youtube.com/watch?v=\(video)" : nil
        let key = keyRegex.find(keyText)?[1]
            ?? body.kotlinLines.lazy.compactMap { keyRegex.matchEntire($0.trimmed)?[1] }.first
        if hasChords(pre) {
            var out = ""
            if title.isNotBlank { out += title.kotlinLines[0].trimmed + "\n" }
            if artist.isNotBlank { out += artist.kotlinLines[0].trimmed + "\n" }
            if let key { out += "Tom: \(key)\n" }
            if let listen { out += "Ouvir: \(listen)\n" }
            out += "\n" + pre
            return out
        }
        // Sem bloco de cifra conhecido: usa o texto visível; o importador ignora menus.
        return hasChords(body) ? (listen.map { "Ouvir: \($0)\n" } ?? "") + body : nil
    }

    static func hasChords(_ text: String) -> Bool { text.kotlinLines.contains(where: ChordSheetTextParser.isChordLine) }
}
