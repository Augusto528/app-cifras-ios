import Foundation
import Testing
@testable import CifrasCore

@Suite struct ScoreTests {
    @Test func inkRoundTripsAndroidFormat() throws {
        let json = #"{"layouts":{"1":[{"color":4291767087,"width":0.12,"points":[1.0,2.0,3.5,2.2],"highlighter":false},{"color":1,"width":0.9,"points":[0,0]}]}}"#
        let ink = try JSONDecoder().decode(SongInk.self, from: Data(json.utf8))
        #expect(ink.strokes(1).count == 2 && ink.strokes(1)[1].highlighter == false && ink.strokes(0).isEmpty)
        #expect(ink.with(1, []).isEmpty)
        let again = try JSONDecoder().decode(SongInk.self, from: JSONEncoder().encode(ink))
        #expect(again == ink)
    }

    @Test func scoreKeepsInkInBackup() throws {
        var s = Score(id: "a", title: "Ave Maria")
        s.ink = SongInk().with(2, [InkStroke(color: 5, width: 0.12, points: [1, 2])])
        var lib = LibraryData(); lib.scores = [s]
        let back = try LibraryData.decode(lib.encoded())
        #expect(back.scores.first?.ink.strokes(2).count == 1)
        #expect(Score(id: "b", title: "x").ink.isEmpty)
    }

    @Test func deleteScoreCleansLinks() {
        var lib = LibraryData()
        lib.scores = [Score(id: "p", title: "P")]
        var song = Song(id: "s", title: "S"); song.scoreId = "p"
        lib.songs = [song]
        lib.setlists = [SetlistData(id: "l", name: "L", items: [SetlistItem(.score("p")), SetlistItem(.song("s"))])]
        lib.deleteScores(["p"])
        #expect(lib.scores.isEmpty && lib.songs[0].scoreId == nil && lib.setlists[0].items.count == 1)
    }

    @Test func markPlayedOncePer30Min() {
        var s = Score(id: "p", title: "P")
        s.markPlayed(at: 1_000); s.markPlayed(at: 60_000); s.markPlayed(at: 1_000 + 31 * 60_000)
        #expect(s.playCount == 2)
        s.lastPage = 99; s.pageCount = 4
        #expect(s.resumePage == 3)
    }

    @Test func twoPagesWhenWide() {
        #expect(ScoreLayout.pagesPerScreen(width: 1200, height: 1000, pageCount: 3) == 2)
        #expect(ScoreLayout.pagesPerScreen(width: 1050, height: 1000, pageCount: 3) == 1)
        #expect(ScoreLayout.pagesPerScreen(width: 1600, height: 1000, pageCount: 1) == 1)
        #expect(ScoreLayout.turn(page: 3, forward: true, perScreen: 2, pageCount: 6) == 4)
        #expect(ScoreLayout.turn(page: 3, forward: false, perScreen: 2, pageCount: 6) == 0)
        #expect(ScoreLayout.turn(page: 5, forward: true, perScreen: 2, pageCount: 6) == 5)
    }

    @Test func cropFindsContent() {
        var luma = [UInt8](repeating: 255, count: 100 * 100)
        for y in 20..<40 { for x in 10..<50 { luma[y * 100 + x] = 0 } }
        let r = ScoreLayout.cropRect(luma: luma, width: 100, height: 100)!
        #expect(abs(r.left - (0.10 - 0.015)) < 1e-9 && abs(r.right - (0.50 + 0.015)) < 1e-9)
        #expect(abs(r.top - 0.185) < 1e-9 && abs(r.bottom - 0.415) < 1e-9)
        #expect(ScoreLayout.cropRect(luma: [UInt8](repeating: 255, count: 4), width: 2, height: 2) == nil)
    }

    @Test func titleFromFile() {
        #expect(scoreTitle(fromFileName: "Ave_Maria.PDF") == "Ave Maria")
        #expect(scoreTitle(fromFileName: ".pdf") == "Partitura")
    }
}
