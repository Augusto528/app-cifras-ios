import Testing
@testable import CifrasCore

@Suite struct NoteAndChordTests {
    @Test func noteParsing() {
        #expect(Note.parse("C")?.semitone == 0)
        #expect(Note.parse("F#")?.semitone == 6)
        #expect(Note.parse("E♭")?.semitone == 3)
        #expect(Note.parse("Cb")?.semitone == 11)
        #expect(Note.parse("H") == nil)
        #expect(Note.parse("C##") == nil)
        #expect(Note.fromSemitone(10, preferFlats: true).description == "Bb")
        #expect(Note.fromSemitone(-2, preferFlats: false).description == "A#")
    }

    @Test(arguments: ["C", "Am", "G7", "D/F#", "F#m7(b5)", "A7(9)", "C7M", "Bbmaj7", "Dsus4", "E7(b13)",
                      "Cº", "C°7", "Cø", "C+", "C5+", "Cadd9", "G6(9)", "D♭", "A4", "Em7/D", "C(9)"])
    func acceptsChords(_ symbol: String) {
        #expect(ChordParser.parse(symbol) != nil, "\(symbol) deveria ser acorde")
    }

    @Test(arguments: ["Amor", "De", "Eu", "Fé", "Cada", "A(", "G/", "C)", "", "  ", "Bom", "Graça"])
    func rejectsWords(_ symbol: String) {
        #expect(ChordParser.parse(symbol) == nil, "\(symbol) não deveria ser acorde")
    }

    @Test func chordParts() {
        let c = ChordParser.parse("D7M/F#")!
        #expect(c.root.description == "D")
        #expect(c.suffix == "7M")
        #expect(c.bass?.description == "F#")
        #expect(c.description == "D7M/F#")
        #expect(ChordParser.parse("Am7")!.isMinor)
        #expect(!ChordParser.parse("Cmaj7")!.isMinor)
    }
}

@Suite struct TransposerTests {
    @Test func symbols() {
        #expect(Transposer.transposeSymbol("D/F#", steps: 2, preferFlats: false) == "E/G#")
        #expect(Transposer.transposeSymbol("A7(9)", steps: 1, preferFlats: true) == "Bb7(9)")
        #expect(Transposer.transposeSymbol("Em", steps: 12, preferFlats: false) == "Em")
        #expect(Transposer.transposeSymbol("|", steps: 3, preferFlats: false) == "|")
        #expect(Transposer.transposeSymbol("(2x)", steps: 3, preferFlats: false) == "(2x)")
    }

    @Test func decoratedSymbols() {
        #expect(Transposer.transposeSymbol("(G", steps: 2, preferFlats: false) == "(A")
        #expect(Transposer.transposeSymbol("D)", steps: 2, preferFlats: false) == "E)")
        #expect(Transposer.transposeSymbol("G*", steps: 2, preferFlats: false) == "A*")
        #expect(Transposer.transposeSymbol("G-D", steps: 2, preferFlats: false) == "A-E")
        #expect(Transposer.transposeSymbol("(A7(9))", steps: 2, preferFlats: false) == "(B7(9))")
    }

    @Test func keys() {
        #expect(Transposer.transposeKey("C", steps: 5, preference: .auto) == "F")
        #expect(Transposer.transposeKey("C", steps: 3, preference: .auto) == "Eb")
        #expect(Transposer.transposeKey("C", steps: 6, preference: .auto) == "F#")
        #expect(Transposer.transposeKey("Am", steps: 5, preference: .auto) == "Dm")
        #expect(Transposer.transposeKey("Am", steps: 1, preference: .auto) == "Bbm")
        #expect(Transposer.transposeKey("Em", steps: 1, preference: .auto) == "Fm")
        #expect(Transposer.transposeKey("C", steps: 1, preference: .sharps) == "C#")
        #expect(Transposer.transposeKey("C", steps: 1, preference: .flats) == "Db")
        #expect(Transposer.transposeKey("xyz", steps: 1, preference: .auto) == nil)
    }

    @Test func normalizeSteps() {
        #expect(Transposer.normalizeSteps(7) == -5)
        #expect(Transposer.normalizeSteps(-7) == 5)
        #expect(Transposer.normalizeSteps(6) == 6)
        #expect(Transposer.normalizeSteps(12) == 0)
    }

    @Test func contentKeepsLyrics() {
        let content = ChordSheetTextParser.parse("G       D\nSanto, santo").content
        let up = Transposer.transposeContent(content, steps: 2, preferFlats: false)
        let line = try! #require(up.sections.first?.lines.first)
        guard case .chords(let l) = line else { Issue.record("linha errada"); return }
        #expect(l.segments.compactMap(\.chord) == ["A", "E"])
        #expect(l.segments.map(\.lyric).joined() == "Santo, santo")
    }
}

@Suite struct CapoTests {
    @Test func smartCapoKeepsRealKey() {
        // Cifra em G sem capo; vou tocar com capo 2: os acordes viram as formas de F.
        let content = ChordSheetTextParser.parse("G  C  D").content
        let k = KeyDisplay(originalKey: "G", content: content, capo: 0, steps: 0, playCapo: 2, preference: .auto)
        #expect(k.shownSteps == -2)
        #expect(k.displayedKey == "G")
        #expect(k.shapeKey == "F")
        #expect(SongChords.of(k.shownContent(content, preference: .auto, degrees: false)) == ["F", "Bb", "C"])
    }

    @Test func writtenWithCapo() {
        // Cifra escrita com capo 3 (formas de C, soa Eb); tocar sem capo mostra as notas reais.
        let content = ChordSheetTextParser.parse("C  F  G").content
        let k = KeyDisplay(originalKey: "Eb", content: content, capo: 3, steps: 0, playCapo: 0, preference: .auto)
        #expect(k.shapeKey == nil)
        #expect(SongChords.of(k.shownContent(content, preference: .auto, degrees: false)) == ["Eb", "Ab", "Bb"])
    }

    @Test func noKeyUsesFirstChord() {
        let content = ChordSheetTextParser.parse("Am  F  C  G").content
        #expect(content.firstChordAsKey == "Am")
        let k = KeyDisplay(originalKey: nil, content: content, capo: 0, steps: 0, playCapo: 0, preference: .auto)
        #expect(k.baseKey == "Am")
    }
}

@Suite struct DegreesTests {
    @Test func degrees() {
        #expect(Degrees.ofChord("C", key: "G") == "IV")
        #expect(Degrees.ofChord("Em", key: "G") == "VIm")
        #expect(Degrees.ofChord("D/F#", key: "G") == "V/VII")
        #expect(Degrees.ofChord("G7", key: "C") == "V7")
        #expect(Degrees.ofChord("Bb", key: "C") == "bVII")
        #expect(Degrees.ofChord("F#", key: "C") == "#IV")
        #expect(Degrees.ofChord("|", key: "C") == nil)
        #expect(Degrees.tonicOf("Am")?.description == "C")
        #expect(Degrees.tonicOf("Dm")?.description == "F")
    }
}

@Suite struct TextTests {
    @Test func normalizer() {
        #expect(TextNormalizer.normalize("  Canção  ") == "cancao")
        #expect(TextNormalizer.normalize("ÁGUA Viva") == "agua viva")
    }

    @Test func duration() {
        #expect(parseDuration("3:30") == 210)
        #expect(parseDuration(":45") == 45)
        #expect(parseDuration("210") == 210)
        #expect(parseDuration("3:60") == nil)
        #expect(parseDuration("5") == nil)
        #expect(parseDuration("61:00") == nil)
        #expect(parseDuration("abc") == nil)
        #expect(formatDuration(210) == "3:30")
        #expect(formatDuration(65) == "1:05")
    }

    @Test func searchIndex() {
        let content = ChordSheetTextParser.parse("G        D\nGrandioso   és Tu\nE|--3--|").content
        let text = SearchIndex.build(title: "Grandioso És", artist: "Fernandinho", content: content)
        #expect(text == " grandioso es fernandinho grandioso es tu ")
    }
}
