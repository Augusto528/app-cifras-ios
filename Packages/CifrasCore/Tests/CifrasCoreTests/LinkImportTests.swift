import Foundation
import Testing
@testable import CifrasCore

@Suite struct SongLinkTests {
    @Test func findsEveryLinkOnce() {
        let links = SongLink.findAll(in: "Olha: https://www.cifraclub.com.br/a/b/, e (https://x.com/c)\nhttps://x.com/c")
        #expect(links.map(\.url) == ["https://www.cifraclub.com.br/a/b/", "https://x.com/c"])
        #expect(links.map(\.site) == [.cifraClub, .generic])
        #expect(SongLink("sem endereço") == nil && SongLink("ftp://x.com/a") == nil)
    }

    @Test func cifraClubKeepsKeyAndCapoFromTheLink() throws {
        let l = try #require(SongLink("https://www.cifraclub.com.br/joao-gilberto/chega-de-saudade/#key=7&capo=2&instrument=guitar"))
        #expect(l.pageUrl == "https://www.cifraclub.com.br/joao-gilberto/chega-de-saudade/imprimir.html?capo=2&keyShape=7")
        #expect(l.title == "Chega de Saudade" && l.artist == "Joao Gilberto")
        let plain = try #require(SongLink("https://m.cifraclub.com.br/a/b/imprimir.html?keyShape=3#key=7"))
        #expect(plain.pageUrl == "https://www.cifraclub.com.br/a/b/imprimir.html?keyShape=3")
        #expect(SongLink("https://naocifraclub.com.br/a/b")?.site == .generic)
    }

    @Test func otherSites() throws {
        let missa = try #require(SongLink("https://musicasparamissa.com.br/musica/gloria-a-deus-ls/"))
        #expect(missa.site == .musicasParaMissa && missa.title == "Gloria a Deus Ls" && missa.site.pageScript.contains("#div-cifra"))
        let banana = try #require(SongLink("https://www.bananacifras.com/simplificada/l/legiao-urbana/tempo-perdido"))
        #expect(banana.title == "Tempo Perdido" && banana.artist == "Legiao Urbana")
    }

    @Test func siteAdIsNotTheArtist() throws {
        let page = ["title": "Canção", "artist": "Mais praticidade no app do Cifra Club", "pre": "G   D\nletra aqui"]
        let raw = String(decoding: try JSONSerialization.data(withJSONObject: page), as: UTF8.self)
        let text = try #require(PageTextExtractor.toImportText(raw))
        let d = try #require(SongLink("https://www.cifraclub.com.br/banda-boa/cancao/")).draft(pageText: text)
        #expect(d.title == "Canção" && d.artist == "Banda Boa" && d.sourceUrl == "https://www.cifraclub.com.br/banda-boa/cancao/")
    }
}

@Suite struct LinkBatchTests {
    static let sheet = "Tom: G\n\nG   D\nletra aqui"

    func batch() -> LinkBatch {
        LinkBatch(SongLink.findAll(in: ["a", "b", "c", "d"].map { "https://www.cifraclub.com.br/banda/\($0)x/" }.joined(separator: "\n")))
    }

    @Test func readsAllThenReviewsOneByOne() {
        var b = batch()
        #expect(b.nextToFetch == 0 && b.reviewIndex == nil)
        b.fetched(0, pageText: Self.sheet); b.fetched(1, pageText: nil); b.fetched(2, pageText: "nada")
        #expect(b.nextToFetch == 3 && b.reviewIndex == nil && !b.isDone)
        b.fetched(3, pageText: Self.sheet)
        #expect(b.reviewIndex == 0 && b.items[0].draft?.title == "Ax" && b.items[0].draft?.artist == "Banda")
        b.review(.skipped, draft: b.items[0].draft!)
        b.review(.saved, draft: b.items[3].draft!)
        #expect(b.isDone && b.items.map(\.status) == [.skipped, .failed, .failed, .saved])
    }

    @Test func saveAllLeavesDuplicatesOut() {
        var b = batch()
        for i in 0..<4 { b.fetched(i, pageText: Self.sheet) }
        var current = b.items[0].draft!
        current.title = "Editada"; current.key = "xyz"
        b.review(.skipped, draft: b.items[0].draft!)
        current.title = "Cx"; current.artist = "banda"
        let saved = b.saveAll(current: current, library: [SongSummary(id: "1", title: "DX", artist: "Banda")])
        #expect(saved.map(\.title) == ["Cx"] && saved[0].key == "")
        #expect(b.items.map(\.status) == [.skipped, .saved, .duplicate, .duplicate] && b.isDone)
    }
}

@Suite struct LyricCaseTests {
    @Test func lowercasesLyricsKeepingChordsLabelsAndTabs() {
        let body = "[INTRO]\nG  D\n\nG        D\nGLÓRIA A DEUS NOS CÉUS\nE PAZ NA TERRA\n\nEm\nÓ SENHOR Jesus\nE|---3---|"
        #expect(LyricCase.apply(body) == "[INTRO]\nG  D\n\nG        D\nGlória a Deus nos céus\ne paz na terra\n\nEm\nÓ Senhor Jesus\nE|---3---|")
        #expect(LyricCase.apply("G\n1. (tu) és") == "G\n1. (Tu) és")
    }

    @Test func titleOnlyChangesAllCapsWords() {
        #expect(LyricCase.title("GLÓRIA A DEUS (Louvores)") == "Glória a Deus (Louvores)")
        #expect(LyricCase.title("Tempo Perdido") == "Tempo Perdido")
    }
}

@Suite struct CategoryTests {
    @Test func tabsFollowPositionAndFallBackToAll() {
        let groups = [LibraryGroup(id: "n", name: "Natal", position: 1), LibraryGroup(id: "l", name: "Louvor", position: 0), LibraryGroup(id: "v", name: "Vazia", position: 2)]
        let items = ["n", "l", "", "sumiu"]
        #expect(LibrarySearch.grouped(items, groups: groups, groupOf: { $0 }).map { $0.0?.name } == ["Louvor", "Natal", nil])
        let tab = { (t: String?) in LibrarySearch.inGroup(items, tab: t, groups: groups, groupOf: { $0 }) }
        #expect(tab("l") == ["l"] && tab(LibrarySearch.noGroup) == ["", "sumiu"] && tab(nil) == items && tab("v") == items)
    }
}

@Suite struct ExportSetlistTests {
    func library() -> LibraryData {
        let content = ChordSheetTextParser.parse("G   D\nletra").content
        var a = Song(id: "a", title: "A", originalKey: "G", content: content); a.scoreId = "p"
        var b = Song(id: "b", title: "B", content: content); b.scoreId = "q"
        return LibraryData(songs: [a, b], setlists: [SetlistData(id: "r", name: "Culto", items: [
            SetlistItem(.separator("Louvor")), SetlistItem(.song("a")), SetlistItem(.song("b"), transposeSteps: 2),
            SetlistItem(.score("q")), SetlistItem(.song("sumiu")),
        ])], scores: [Score(id: "p", title: "P"), Score(id: "q", title: "Q")])
    }

    func shape(_ parts: [ExportPart]) -> [String] {
        parts.map { switch $0 { case .rows(let r): r[0].text; case .score(let s): "pdf:" + s } }
    }

    @Test func scoresComeAfterTheirSongOrInTheirOwnPlace() {
        let lib = library()
        #expect(shape(lib.exportParts(setlist: "r", lyricsOnly: false, includeScores: true)) == ["Culto", "A", "pdf:p", "B", "pdf:q"])
        #expect(shape(lib.exportParts(setlist: "r", lyricsOnly: true, includeScores: false)) == ["Culto", "A", "B"])
        #expect(lib.hasScores(setlist: "r"))
        guard case .rows(let index) = lib.exportParts(setlist: "r", lyricsOnly: false, includeScores: false)[0] else { return }
        #expect(index.map(\.text) == ["Culto", "", "LOUVOR", "1. A (Tom: G)", "2. B", "3. Q (partitura)"])
    }
}
