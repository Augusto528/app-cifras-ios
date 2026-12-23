/// Padroniza a letra das cifras importadas: tudo em minúsculas, com a primeira letra de cada estrofe
/// em maiúscula. Acordes, seções e tablaturas ficam como estão. Nomes sagrados comuns no repertório
/// (Deus, Jesus, Maria…) continuam com maiúscula.
public enum LyricCase {
    static let tab = Rx(#"^\s*[EADGBe]\s?[|:].*-.*$"#)
    static let word = Rx(#"\p{L}+"#)

    /// Em minúsculas; a palavra volta com inicial maiúscula.
    static let proper: Set<String> = [
        "deus", "jesus", "cristo", "maria", "josé", "senhor", "senhora", "pai", "espírito",
        "trindade", "emanuel", "javé", "iavé", "jeová", "messias", "salvador", "redentor",
    ]

    public static func apply(_ body: String) -> String {
        var newParagraph = true
        return body.kotlinLines.map { line in
            if line.isBlank || line.trimmed.hasPrefix("[") { newParagraph = true; return line }
            if ChordSheetTextParser.isChordLine(line) || tab.matches(line) { return line }
            defer { newParagraph = false }
            return lyric(line, capitalizeFirst: newParagraph)
        }.joined(separator: "\n")
    }

    /// Palavras do título escritas todas em maiúsculas vão para minúsculas, com inicial maiúscula no
    /// começo e nos nomes sagrados: "GLÓRIA A DEUS (Louvores)" fica "Glória a Deus (Louvores)".
    public static func title(_ text: String) -> String {
        guard word.findAll(text).contains(where: { $0.count >= 2 && $0 == $0.uppercased() }) else { return text }
        var first = true
        return word.replace(in: text) { found in
            var w = found == found.uppercased() ? found.lowercased() : found
            if first || proper.contains(w.lowercased()) { w = w.firstUppercased }
            first = false
            return w
        }
    }

    private static func lyric(_ line: String, capitalizeFirst: Bool) -> String {
        var first = capitalizeFirst
        return word.replace(in: line.lowercased()) { w in
            guard first || proper.contains(w) else { return w }
            first = false
            return w.firstUppercased
        }
    }
}
