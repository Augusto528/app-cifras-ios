import Foundation

/// Um site de cifras que o app sabe ler. Site novo = um caso novo aqui.
public enum SongSite: Sendable, CaseIterable {
    // A ordem importa: o primeiro que reconhecer o endereço é usado.
    case cifraClub, musicasParaMissa, bananaCifras, generic

    public var name: String {
        switch self {
        case .cifraClub: "Cifra Club"
        case .musicasParaMissa: "Músicas para Missa"
        case .bananaCifras: "Banana Cifras"
        case .generic: "Outro site (leitura genérica)"
        }
    }

    func matches(host: String) -> Bool {
        let isHost = { (domain: String) in host == domain || host.hasSuffix("." + domain) }
        switch self {
        case .cifraClub: return isHost("cifraclub.com.br") || isHost("cifraclub.com")
        case .musicasParaMissa: return isHost("musicasparamissa.com.br")
        case .bananaCifras: return isHost("bananacifras.com")
        case .generic: return true
        }
    }

    /// Script que lê a página carregada; o resultado vai para `PageTextExtractor.toImportText`.
    public var pageScript: String {
        self == .musicasParaMissa
            ? PageTextExtractor.makeScript(title: "#titulo-musica", artist: "", key: "", pre: "#div-cifra")
            : PageTextExtractor.script
    }
}

/// Um endereço reconhecido: o site, a página a carregar e o que dá para saber só pelo link.
public struct SongLink: Sendable, Equatable {
    public let url: String
    public let site: SongSite
    public let title: String
    public let artist: String
    /// Página que o app carrega para ler a cifra (no Cifra Club, a versão para impressão).
    public let pageUrl: String

    static let urlRegex = Rx(#"https?://\S+"#, ignoreCase: true)

    /// Todos os endereços de um texto, na ordem, sem repetir.
    public static func findAll(in text: String) -> [SongLink] {
        var seen = Set<String>()
        return urlRegex.findAll(text).compactMap { raw in
            var s = raw
            while let last = s.last, ".,)];".contains(last) { s.removeLast() }
            return seen.insert(s).inserted ? SongLink(s) : nil
        }
    }

    public init?(_ address: String) {
        let text = address.trimmed
        guard let c = URLComponents(string: text), let host = c.host?.lowercased(), !host.isEmpty,
              ["http", "https"].contains(c.scheme?.lowercased() ?? "") else { return nil }
        let site = SongSite.allCases.first { $0.matches(host: host) } ?? .generic
        let path = c.path.splitKeepingEmpty("/").filter(\.isNotBlank)
        var title = "", artist = "", page = text
        switch site {
        case .cifraClub:
            // /artista/musica/ (às vezes seguido de "imprimir.html", "#tabs=..." etc.)
            let raw = c.percentEncodedPath.splitKeepingEmpty("/").filter { $0.isNotBlank && !$0.contains(".") }
            let parts = path.filter { !$0.contains(".") }
            artist = parts.first.map(Self.slugToTitle) ?? ""
            title = parts.count > 1 ? Self.slugToTitle(parts[1]) : ""
            if raw.count > 1 { page = Self.printPage(raw[0], raw[1], c) }
        case .musicasParaMissa:
            // /musica/gloria-a-deus-ls/
            if path.first == "musica", path.count > 1 { title = Self.slugToTitle(path[1]) }
        case .bananaCifras:
            // /a/artista/musica ou /simplificada/a/artista/musica
            if path.count > 1 { title = Self.slugToTitle(path[path.count - 1]); artist = Self.slugToTitle(path[path.count - 2]) }
        case .generic: break
        }
        url = text; self.site = site; self.title = title; self.artist = artist; pageUrl = page
    }

    /// Versão para impressão, sem menus. O tom e o capotraste escolhidos no site (no link vêm depois do
    /// "#", como `key=7`) seguem para ela; na impressão o site chama o tom de `keyShape`.
    private static func printPage(_ artist: String, _ song: String, _ c: URLComponents) -> String {
        var params: [(name: String, value: String)] = []
        func set(_ name: String, _ value: String) {
            if let i = params.firstIndex(where: { $0.name == name }) { params[i].value = value } else { params.append((name, value)) }
        }
        for raw in [c.percentEncodedQuery, c.percentEncodedFragment].compactMap({ $0 }) {
            for p in raw.splitKeepingEmpty("&") {
                guard let eq = p.firstIndex(of: "="), eq > p.startIndex else { continue }
                set(String(p[..<eq]), String(p[p.index(after: eq)...]))
            }
        }
        if let key = params.first(where: { $0.name == "key" })?.value, !params.contains(where: { $0.name == "keyShape" }) {
            params.append(("keyShape", key))
        }
        params.removeAll { $0.name == "key" || $0.name == "instrument" }
        let query = params.map { "\($0.name)=\($0.value)" }.joined(separator: "&")
        return "https://www.cifraclub.com.br/\(artist)/\(song)/imprimir.html" + (query.isEmpty ? "" : "?" + query)
    }

    private static let smallWords: Set<String> = ["de", "da", "do", "das", "dos", "e", "o", "a", "os", "as", "em", "no", "na"]

    /// "joao-gilberto" vira "Joao Gilberto". Acentos não estão no endereço; dá para corrigir na prévia.
    static func slugToTitle(_ slug: String) -> String {
        slug.replacingOccurrences(of: "-", with: " ").words
            .map { smallWords.contains($0.lowercased()) ? $0.lowercased() : $0.firstUppercased }
            .joined(separator: " ").firstUppercased
    }

    /// Rascunho a partir do texto lido da página; título e artista que faltarem vêm do endereço.
    public func draft(pageText: String) -> ImportDraft {
        var d = TextImporter.import(pageText, sourceUrl: url)
        if d.title.isBlank { d.title = title }
        if d.artist.isBlank { d.artist = artist }
        return d
    }
}

/// Importação de vários links: lê um por vez, revisa um a um e termina num resumo.
public struct LinkBatch: Sendable, Equatable {
    public enum Status: Sendable, Equatable { case waiting, ready, failed, saved, skipped, duplicate }

    public struct Item: Sendable, Equatable {
        public var link: SongLink
        public var status = Status.waiting
        public var draft: ImportDraft?
    }

    public private(set) var items: [Item]

    public init(_ links: [SongLink]) { items = links.map { Item(link: $0) } }

    /// Próximo link a ler; nulo quando todos já foram lidos.
    public var nextToFetch: Int? { items.firstIndex { $0.status == .waiting } }
    /// Música em revisão; nulo enquanto lê e depois que acaba.
    public var reviewIndex: Int? { nextToFetch == nil ? items.firstIndex { $0.status == .ready } : nil }
    public var isDone: Bool { nextToFetch == nil && reviewIndex == nil }

    /// Texto lido da página de um link (nulo se não deu para ler).
    public mutating func fetched(_ i: Int, pageText: String?) {
        guard items.indices.contains(i), items[i].status == .waiting else { return }
        if let pageText {
            let draft = items[i].link.draft(pageText: pageText)
            if !ChordSheetTextParser.parse(draft.body).content.isEmpty {
                items[i].draft = draft
                items[i].status = .ready
                return
            }
        }
        items[i].status = .failed
    }

    /// Conclui a revisão da música atual (salva ou pulada) com o rascunho como ficou.
    public mutating func review(_ status: Status, draft: ImportDraft) {
        guard let i = reviewIndex else { return }
        items[i].draft = draft
        items[i].status = status
    }

    /// "Salvar todas": devolve as músicas a gravar, da atual em diante. As que já existem na biblioteca
    /// (ou se repetem no lote) ficam no resumo, para não substituir nada sem perguntar.
    public mutating func saveAll(current: ImportDraft, library: [SongSummary]) -> [ImportDraft] {
        guard let first = reviewIndex else { return [] }
        items[first].draft = current
        var out: [ImportDraft] = []
        let same = { (a: ImportDraft, b: ImportDraft) in
            TextNormalizer.normalize(a.title) == TextNormalizer.normalize(b.title)
                && TextNormalizer.normalize(a.artist) == TextNormalizer.normalize(b.artist)
        }
        for i in items.indices where items[i].status == .ready {
            guard var d = items[i].draft else { continue }
            if d.title.isBlank { d.title = items[i].link.title }
            if d.key.isNotBlank, !TextImporter.isValidKey(d.key.trimmed) { d.key = "" }
            if d.title.isBlank || findDuplicate(in: library, title: d.title, artist: d.artist) != nil || out.contains(where: { same($0, d) }) {
                items[i].status = .duplicate
            } else {
                items[i].status = .saved
                out.append(d)
            }
            items[i].draft = d
        }
        return out
    }
}
