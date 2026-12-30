/// Um pedaço do PDF exportado: uma cifra em linhas ou uma partitura inteira (páginas do PDF original).
public enum ExportPart: Sendable, Equatable {
    case rows([ExportLayout.Row])
    case score(String)
}

extension LibraryData {
    /// Partituras que o repertório tem: as que são itens dele e as ligadas às cifras.
    public func hasScores(setlist id: String) -> Bool {
        exportParts(setlist: id, lyricsOnly: false, includeScores: true).contains { if case .score = $0 { true } else { false } }
    }

    /// Repertório inteiro: índice e depois cada cifra no tom e capo do item. A partitura ligada a uma cifra
    /// sai logo depois dela; a que é item sai na sua posição, e nenhuma se repete. Sem `includeScores`,
    /// as partituras ficam só no índice.
    public func exportParts(setlist id: String, lyricsOnly: Bool, includeScores: Bool,
                            preference: AccidentalPreference = .auto) -> [ExportPart] {
        guard let setlist = setlist(id) else { return [] }
        let byId = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let known = Set(scores.map(\.id))
        let asItems = Set(setlist.items.compactMap { if case .score(let s) = $0.kind { s } else { nil } })
        var used = Set<String>()
        var parts: [ExportPart] = []
        var index: [ExportLayout.Row] = [ExportLayout.Row(text: setlist.name, kind: .title), ExportLayout.Row(text: "", kind: .blank)]
        var number = 0
        for item in setlist.items {
            switch item.kind {
            case .separator(let title):
                index.append(ExportLayout.Row(text: title.uppercased(), kind: .label))
            case .score(let sid):
                guard let score = score(sid) else { continue }
                number += 1
                index.append(ExportLayout.Row(text: "\(number). \(score.title) (partitura)", kind: .index))
                if includeScores, used.insert(sid).inserted { parts.append(.score(sid)) }
            case .song(let sid):
                guard let song = byId[sid] else { continue }
                number += 1
                let capo = item.playCapo ?? song.effectivePlayCapo
                let display = KeyDisplay(originalKey: song.originalKey, content: song.content, capo: song.capo,
                                         steps: item.transposeSteps ?? song.transposeSteps, playCapo: capo, preference: preference)
                let info = [display.displayedKey.map { "Tom: \($0)" }, capo > 0 ? "Capo \(capo)ª" : nil].compactMap { $0 }.joined(separator: " · ")
                index.append(ExportLayout.Row(text: "\(number). \(song.title)" + (info.isEmpty ? "" : " (\(info))"), kind: .index))
                parts.append(.rows(ExportLayout.rows(
                    title: song.title, artist: song.artist, info: info,
                    shown: display.shownContent(song.content, preference: preference, degrees: false), lyricsOnly: lyricsOnly)))
                if includeScores, let linked = song.scoreId, known.contains(linked), !asItems.contains(linked), used.insert(linked).inserted {
                    parts.append(.score(linked))
                }
            }
        }
        return [.rows(index)] + parts
    }
}
