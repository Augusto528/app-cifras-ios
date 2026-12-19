import Foundation
import Testing
@testable import CifrasCore

@Suite struct SongToolsTests {
    private func song(_ id: String, _ title: String = "T", content: String = "") -> Song {
        var s = Song(id: id, title: title)
        s.content = ChordSheetTextParser.parse(content).content
        return s
    }

    @Test func historyKeeps20AndSkipsNoChange() {
        let a = song("a", content: "Am G\nOlá mundo")
        var log: [SongHistoryEntry] = []
        #expect(SongHistoryLog.record(a, replacedBy: a, in: log, now: 1).isEmpty)
        for i in 1...25 {
            var b = a; b.title = "v\(i)"
            log = SongHistoryLog.record(a, replacedBy: b, in: log, now: Int64(i))
        }
        let mine = SongHistoryLog.entries(of: "a", in: log)
        #expect(mine.count == 20 && mine.first?.savedAt == 25 && mine.last?.savedAt == 6)
        #expect(SongHistoryLog.entries(of: "x", in: log).isEmpty)
    }

    @Test func relativeDays() {
        #expect(RelativeDays.ago(0) == "hoje" && RelativeDays.ago(1) == "ontem" && RelativeDays.ago(5) == "há 5 dias")
        #expect(RelativeDays.ago(21) == "há 3 semanas" && RelativeDays.ago(90) == "há 3 meses" && RelativeDays.ago(400) == "há 1 ano")
    }

    @Test func eventsOnlyPastSetlistsWithTheSong() {
        var lib = LibraryData(songs: [song("a")])
        lib.setlists = [
            SetlistData(id: "1", name: "Velho", eventDate: 100, items: [SetlistItem(.song("a"))]),
            SetlistData(id: "2", name: "Recente", eventDate: 200, items: [SetlistItem(.song("a"))]),
            SetlistData(id: "3", name: "Futuro", eventDate: 900, items: [SetlistItem(.song("a"))]),
            SetlistData(id: "4", name: "Sem a música", eventDate: 150, items: []),
            SetlistData(id: "5", name: "Sem data", items: [SetlistItem(.song("a"))]),
        ]
        #expect(lib.events(of: "a", today: 500).map(\.name) == ["Recente", "Velho"])
    }

    @Test func versionsFlow() {
        var lib = LibraryData(songs: [song("a")])
        lib.songs[0].transposeSteps = 2
        let b = lib.newVersion(of: "a", name: " Acústica ", newId: "b", now: 5)
        #expect(b == "b" && lib.songs[1].versionGroup == "a" && lib.songs[1].versionName == "Acústica")
        #expect(lib.versions(of: "b").map(\.id) == ["a", "b"])
        lib.makeMainVersion("b")
        #expect(lib.songs[1].versionGroup == nil && lib.songs[0].versionGroup == "b")
        lib.renameVersion("a", to: "")
        #expect(lib.songs[0].versionName == nil)
        lib.setlists = [SetlistData(id: "r", name: "R", items: [SetlistItem(.song("a"), transposeSteps: 3, playCapo: 2)])]
        lib.chooseVersion(setlist: "r", item: 0, songId: "b", now: 9)
        let item = lib.setlists[0].items[0]
        #expect(item.kind == .song("b") && item.transposeSteps == nil && item.playCapo == nil)
    }

    @Test func songInkRoundTrips() throws {
        var s = song("a")
        s.ink = SongInk().with(2, [InkStroke(color: 1, width: 0.12, points: [0, 1])])
        let back = try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(s))
        #expect(back.ink.strokes(2).count == 1)
        #expect(try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(song("b"))).ink.isEmpty)
    }

    @Test func exportRowsAndFont() {
        let content = ChordSheetTextParser.parse("[Refrão]\nAm   G\nOlá mundo lindo").content
        let rows = ExportLayout.rows(title: "Música", artist: "Banda", info: "Tom: Am", shown: content, lyricsOnly: false)
        #expect(rows.first == .init(text: "Música", kind: .title))
        #expect(rows.contains { $0.kind == .chords } && rows.contains { $0.kind == .label })
        let lyrics = ExportLayout.rows(title: "M", artist: "", info: "", shown: content, lyricsOnly: true)
        #expect(!lyrics.contains { $0.kind == .chords })
        #expect(ExportLayout.fontSize(for: rows) == 11)
        let wide = [ExportLayout.Row(text: String(repeating: "a", count: 200), kind: .lyric)]
        #expect(ExportLayout.fontSize(for: wide) == 6.5)
    }
}
