import Foundation
import Testing
@testable import CifrasCore

@Suite struct ParserTests {
    static let sample = """
    Tom: G
    Capo: 2

    [Intro] G  D  Em  C

    [Primeira Parte]
    G              D
    Santo, santo é o Senhor
    Em          C
    Digno de louvor

    Refrão:
    C        D       G
    Aleluia, aleluia
    E|---3---|
    """

    @Test func metadataAndSections() {
        let p = ChordSheetTextParser.parse(Self.sample)
        #expect(p.key == "G")
        #expect(p.capo == 2)
        #expect(p.content.sections.map(\.label) == ["Intro", "Primeira Parte", "Refrão"])
        #expect(p.content.sections.map(\.type) == [.intro, .verse, .chorus])
    }

    @Test func chordsAlignWithSyllables() {
        let p = ChordSheetTextParser.parse(Self.sample)
        guard case .chords(let line) = p.content.sections[1].lines[0] else { Issue.record("não é linha de acordes"); return }
        #expect(line.segments == [Segment(chord: "G", lyric: "Santo, santo é "), Segment(chord: "D", lyric: "o Senhor")])
    }

    @Test func inlineIntroKeepsColumn() {
        let p = ChordSheetTextParser.parse(Self.sample)
        guard case .chords(let line) = p.content.sections[0].lines[0] else { Issue.record("não é linha de acordes"); return }
        #expect(line.segments.compactMap(\.chord) == ["G", "D", "Em", "C"])
        #expect(line.segments.first?.chord == nil) // recuo de "[Intro] "
    }

    @Test func tabsArePreserved() {
        let p = ChordSheetTextParser.parse(Self.sample)
        #expect(p.content.sections[2].lines.last == .tab("E|---3---|"))
    }

    @Test func metadataVariants() {
        #expect(ChordSheetTextParser.parse("Capotraste na 3ª casa\nG").capo == 3)
        #expect(ChordSheetTextParser.parse("Sem capo\nG").capo == 0)
        #expect(ChordSheetTextParser.parse("tom: f#m\nG").key == "F#m")
        #expect(ChordSheetTextParser.parse("Afinação: Drop D\nG").tuning == "Drop D")
    }

    @Test func lyricWordsAreNotChords() {
        #expect(ChordSheetTextParser.isChordLine("G  D/F#  Em7  C(9)"))
        #expect(ChordSheetTextParser.isChordLine("| G | D | x2"))
        #expect(ChordSheetTextParser.isChordLine("(G  D)"))
        #expect(!ChordSheetTextParser.isChordLine("Eu te louvo"))
        #expect(!ChordSheetTextParser.isChordLine("A Deus a glória"))
        #expect(!ChordSheetTextParser.isChordLine(""))
    }

    @Test func specialSpacesAreNormalized() {
        let text = "G\u{00A0}\u{00A0}D\u{200B}\r\nSanto"
        #expect(ChordSheetTextParser.normalizeText(text) == "G  D\nSanto")
    }

    @Test func formatterRoundTrip() {
        let p = ChordSheetTextParser.parse(Self.sample)
        let text = ChordSheetFormatter.format(p.content)
        let again = ChordSheetTextParser.parse(text)
        #expect(again.content == p.content)
    }

    @Test func formatterSeparatesTouchingChords() {
        let line = ChordLyricLine(segments: [Segment(chord: "Am7(9)", lyric: "a"), Segment(chord: "D", lyric: "mor")])
        #expect(ChordSheetFormatter.formatLine(.chords(line)) == ["Am7(9) D", "a      mor"])
    }

    @Test func jsonMatchesAndroidFormat() throws {
        let content = SongContent(sections: [Section(type: .chorus, label: "Refrão", lines: [
            .chords(ChordLyricLine(segments: [Segment(chord: "G", lyric: "Santo, "), Segment(chord: "D/F#", lyric: "santo")])),
            .tab("E|---3---|"),
            .comment("(2x)"),
            .blank,
        ])])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(data: try encoder.encode(content), encoding: .utf8)!
        #expect(json.contains(#"{"kind":"tab","text":"E|---3---|"}"#))
        #expect(json.contains(#"{"kind":"chords"}"#))
        let android = #"{"version":1,"sections":[{"type":"CHORUS","label":"Refrão","lines":[{"kind":"chords","segments":[{"chord":"G","lyric":"Santo, "},{"chord":"D/F#","lyric":"santo"}]},{"kind":"tab","text":"E|---3---|"},{"kind":"comment","text":"(2x)"},{"kind":"chords"}],"extra":1}]}"#
        let decoded = try JSONDecoder().decode(SongContent.self, from: Data(android.utf8))
        #expect(decoded == content)
    }
}

@Suite struct ImporterTests {
    @Test func pastedText() {
        let text = """
        Grandioso És Tu - Fernandinho
        Ouvir: https://www.youtube.com/watch?v=abcdefghijk
        Tom: A

        A           E
        Senhor meu Deus
        """
        let d = TextImporter.import(text)
        #expect(d.title == "Grandioso És Tu")
        #expect(d.artist == "Fernandinho")
        #expect(d.key == "A")
        #expect(d.listenUrl == "https://www.youtube.com/watch?v=abcdefghijk")
        #expect(d.body == "A           E\nSenhor meu Deus")
    }

    @Test func pageJunkIsDropped() {
        let text = """
        Entrar
        Menu
        Aprenda violão
        Escolas
        Oceanos
        Hillsong
        [Intro] Bm  A  G
        """
        let d = TextImporter.import(text)
        #expect(d.title == "Oceanos")
        #expect(d.artist == "Hillsong")
    }

    @Test func wrappedChordTowerIsJoined() {
        let content = ChordSheetTextParser.parse("[Intro]\nG\nD\nEm\nC").content
        let merged = WrappedChordLines.merge(content)
        #expect(merged.sections[0].lines.count == 1)
        guard case .chords(let l) = merged.sections[0].lines[0] else { Issue.record("errado"); return }
        #expect(l.segments.compactMap(\.chord) == ["G", "D", "Em", "C"])
    }

    @Test func validKeys() {
        #expect(TextImporter.isValidKey("F#"))
        #expect(TextImporter.isValidKey("Bbm"))
        #expect(!TextImporter.isValidKey("H"))
        #expect(!TextImporter.isValidKey("Sol"))
    }

    @Test func duplicates() {
        var a = SongSummary(id: "1", title: "Tempo Perdido", artist: "Legião Urbana")
        a.versionGroup = nil
        let b = SongSummary(id: "2", title: "Outra", artist: "")
        #expect(findDuplicate(in: [a, b], title: "tempo perdido", artist: "Legião")?.id == "1")
        #expect(findDuplicate(in: [a, b], title: "Tempo Perdido", artist: "")?.id == "1")
        #expect(findDuplicate(in: [a, b], title: "Tempo Perdido", artist: "Capital") == nil)
        #expect(findDuplicate(in: [a, b], title: "", artist: "") == nil)
    }

    @Test func pageExtractorBuildsImportText() {
        let pre = "G       D\nSanto, santo"
        let text = PageTextExtractor.build(title: "Santo\nmais", artist: "Artista", keyText: "Tom: G", pre: pre, body: "", video: "abcdefghijk")
        #expect(text == "Santo\nArtista\nTom: G\nOuvir: https://www.youtube.com/watch?v=abcdefghijk\n\nG       D\nSanto, santo")
        #expect(PageTextExtractor.build(title: "x", artist: "", keyText: "", pre: "", body: "sem acordes aqui") == nil)
    }

    @Test func pageExtractorReadsScriptJson() {
        let json = #"{"url":"u","title":"Santo","artist":"A","key":"","pres":["menu","G   D\nSanto"],"rawPres":[],"pre":"","video":"","body":""}"#
        #expect(PageTextExtractor.toImportText(json) == "Santo\nA\n\nG   D\nSanto")
        #expect(PageTextExtractor.toImportText("null") == nil)
        #expect(PageTextExtractor.script.contains("querySelectorAll('pre')"))
    }

    @Test func ocrLayoutKeepsColumns() {
        // Acordes em cima (G na coluna 0, D na coluna 6), letra embaixo; 10 px por letra.
        let words = [
            OcrWord(text: "G", left: 100, top: 0, right: 110, bottom: 20),
            OcrWord(text: "D", left: 160, top: 2, right: 170, bottom: 22),
            OcrWord(text: "Santo", left: 100, top: 30, right: 150, bottom: 50),
            OcrWord(text: "santo", left: 160, top: 30, right: 210, bottom: 50),
        ]
        #expect(OcrLayout.toText(words) == "G     D\nSanto santo")
    }

    @Test func prefersFullTextWhenCleanReadingLosesMost() throws {
        let full = "Am       G\nSó a primeira parte\n\nC        F\nSegunda parte da música\n\nAm       G\nTerceira parte aqui"
        let json = try JSONSerialization.data(withJSONObject: [
            "title": "Música", "artist": "Banda", "pres": ["Am       G\nSó a primeira parte"], "rawPres": [full], "body": "",
        ])
        let text = PageTextExtractor.toImportText(String(decoding: json, as: UTF8.self))
        #expect(text?.contains("Terceira parte aqui") == true)
    }
}
