import Testing
@testable import CifrasCore

@Suite struct ChordFormulaTests {
    @Test(arguments: [
        ("C", [0, 4, 7]),
        ("Cm", [0, 3, 7]),
        ("C7", [0, 4, 7, 10]),
        ("C7M", [0, 4, 7, 11]),
        ("Cmaj7", [0, 4, 7, 11]),
        ("Cm7(b5)", [0, 3, 6, 10]),
        ("Cø", [0, 3, 6, 10]),
        ("Cº", [0, 3, 6]),
        ("C°7", [0, 3, 6, 9]),
        ("C+", [0, 4, 8]),
        ("C5+", [0, 4, 8]),
        ("C6", [0, 4, 7, 9]),
        ("C7(9)", [0, 4, 7, 10, 14]),
        ("C9", [0, 4, 7, 10, 14]),
        ("C(9)", [0, 4, 7, 14]),
        ("Cadd9", [0, 4, 7, 14]),
        ("C7(b9)", [0, 4, 7, 10, 13]),
        ("C7(9-)", [0, 4, 7, 10, 13]),
        ("Csus4", [0, 5, 7]),
        ("C4", [0, 5, 7]),
        ("C7(4)", [0, 5, 7, 10]),
        ("C5", [0, 7]),
        ("C7+", [0, 4, 7, 11]),
    ])
    func intervals(_ symbol: String, _ expected: [Int]) {
        #expect(ChordFormulas.of(symbol)?.intervals == expected, "\(symbol)")
    }

    @Test func bass() {
        let f = ChordFormulas.of("D/F#")!
        #expect(f.root == 2)
        #expect(f.bass == 6)
        #expect(f.lowest == 6)
        #expect(ChordFormulas.of("C/C")?.bass == nil)
        #expect(ChordFormulas.of("C7(9)")!.optional == [7])
    }
}

@Suite struct VoicerTests {
    func shapes(_ symbol: String) -> [String] {
        GuitarVoicer.voicings(ChordFormulas.of(symbol)!).map(\.description)
    }

    @Test func openChordsComeFirst() {
        #expect(shapes("C").first == "x32010")
        #expect(shapes("G").contains("320003"))
        #expect(shapes("Am").first == "x02210")
        #expect(shapes("D").first == "xx0232")
        #expect(shapes("E").first == "022100")
    }

    @Test func bassNoteIsLowest() {
        for v in GuitarVoicer.voicings(ChordFormulas.of("D/F#")!) {
            let first = v.frets.firstIndex { $0 >= 0 }!
            #expect((GuitarVoicer.standardTuning[first] + v.frets[first]) % 12 == 6, "\(v)")
        }
    }

    @Test func barreDetection() {
        #expect(GuitarVoicing([1, 3, 3, 2, 1, 1]).barre == 0...5)
        #expect(GuitarVoicing([-1, 3, 2, 0, 1, 0]).barre == nil)
        #expect(GuitarVoicing([-1, 3, 2, 0, 1, 0]).baseFret == 1)
    }

    @Test func keyboard() {
        #expect(KeyboardVoicer.voicing(ChordFormulas.of("C")!).all == [60, 64, 67])
        let slash = KeyboardVoicer.voicing(ChordFormulas.of("C/E")!)
        #expect(slash.bassNote.map { $0 % 12 } == 4)
        #expect(slash.all.allSatisfy(KeyboardVoicer.range.contains))
    }
}

@Suite struct ChordBuilderTests {
    @Test func brazilianNames() {
        var b = ChordBuilder()
        b = b.withQuality(.menor).toggleSeventh(.menor).toggleNinth(.justa)
        #expect(b.symbol == "Cm7(9)")

        var h = ChordBuilder()
        h.root = "F#"
        #expect(h.withQuality(.meioDiminuto).symbol == "F#m7(b5)")
        #expect(ChordBuilder().withQuality(.aumentado).symbol == "C5+")
        #expect(ChordBuilder().withQuality(.sus4).toggleSeventh(.menor).symbol == "C7(4)")
        #expect(ChordBuilder().toggleSeventh(.maior).toggleNinth(.justa).symbol == "C7M(9)")
        #expect(ChordBuilder().toggleSeventh(.menor).toggleNinth(.bemol).symbol == "C7(9-)")
        #expect(ChordBuilder().withQuality(.diminuto).toggleSeventh(.menor).symbol == "Cº7")
        #expect(ChordBuilder().withBass("E").symbol == "C/E")
        #expect(ChordBuilder().withBass("C").symbol == "C")
        #expect(ChordBuilder().withQuality(.aumentado).withQuality(.aumentado).quality == .maior)
    }

    @Test func builtSymbolsAreParsable() {
        let b = ChordBuilder().withQuality(.menor).toggleSeventh(.menor).toggleEleventh(.justa)
        #expect(ChordParser.parse(b.symbol) != nil)
    }
}
