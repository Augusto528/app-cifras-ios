import Foundation
import Testing
@testable import CifrasCore

@Suite struct BackupTests {
    static let content = ChordSheetTextParser.parse("[Refrão]\nG   D\nCanto alto").content

    static func song(_ id: String, _ title: String, artist: String = "Banda", body: SongContent = content) -> Song {
        Song(id: id, title: title, artist: artist, originalKey: "G", content: body)
    }

    static func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cifras-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func readsAndroidBackupJson() throws {
        let json = """
        {"format":"cifras-backup","formatVersion":1,"exportedAt":1765411200000,"appVersion":"0.1.10",
         "songs":[{"id":"s1","title":"Canção","artist":"","originalKey":"G","capo":2,
                   "content":{"version":1,"sections":[{"type":"CHORUS","label":"Refrão","lines":[
                     {"kind":"chords","segments":[{"chord":"G7M","lyric":"O pato "},{"chord":"E7(9)","lyric":"cantando"}]},
                     {"kind":"tab","text":"E|---3---|"}]}]},
                   "createdAt":1,"updatedAt":2,"isFavorite":true,"transposeSteps":-2,"notes":"",
                   "folderId":"f1","playCount":3}],
         "setlists":[{"id":"r1","name":"Culto","createdAt":1,"updatedAt":2,"songIds":["s1"],
                      "items":["sep:Louvor","song:s1","score:p1"],
                      "itemKeys":[{"color":4291767087},{"transposeSteps":2,"collapsed":"1,3"},null],
                      "eventDate":20000}],
         "scores":[{"id":"p1","title":"Partitura","artist":"","pageCount":3,"createdAt":1,"updatedAt":2}],
         "folders":[{"id":"f1","name":"Louvor","parentId":null,"createdAt":1,"color":null,"position":0}]}
        """
        let data = try LibraryData.decode(Data(json.utf8))
        let s = try #require(data.songs.first)
        #expect(s.capo == 2 && s.isFavorite && s.transposeSteps == -2 && s.playCount == 3)
        #expect(s.folderIds == ["f1"])
        #expect(s.content.sections.first?.type == .chorus)
        let items = try #require(data.setlists.first?.items)
        #expect(items.map(\.kind) == [.separator("Louvor"), .song("s1"), .score("p1")])
        #expect(items[0].color == 4291767087)
        #expect(items[1].transposeSteps == 2 && items[1].collapsed == [1, 3])
        #expect(data.scores.first?.isFavorite == false)
        #expect(data.setlists.first?.eventDate == 20000)
    }

    @Test func oldSetlistUsesSongIds() throws {
        let json = #"{"format":"cifras-backup","formatVersion":1,"songs":[],"setlists":[{"id":"r","name":"x","createdAt":0,"updatedAt":0,"songIds":["a","b"]}]}"#
        let data = try LibraryData.decode(Data(json.utf8))
        #expect(data.setlists.first?.items.map(\.kind) == [.song("a"), .song("b")])
    }

    @Test func refusesOtherFormatsAndNewerVersions() {
        #expect(throws: LibraryData.FormatError.notABackup) {
            try LibraryData.decode(Data(#"{"format":"outro","songs":[]}"#.utf8))
        }
        #expect(throws: LibraryData.FormatError.newerVersion(2)) {
            try LibraryData.decode(Data(#"{"format":"cifras-backup","formatVersion":2}"#.utf8))
        }
    }

    @Test func roundTripKeepsEverything() throws {
        var song = Self.song("s1", "Canção")
        song.folderIds = ["f1"]; song.bpm = 72; song.playCapo = 3; song.scoreId = "p1"
        let lib = LibraryData(
            songs: [song],
            setlists: [SetlistData(id: "r1", name: "Culto", items: [
                SetlistItem(.separator("Louvor"), color: 1), SetlistItem(.song("s1"), transposeSteps: -1, collapsed: [0, 2]),
            ])],
            scores: [Score(id: "p1", title: "Partitura", pageCount: 2)],
            folders: [Folder(id: "f1", name: "Louvor")],
            groups: [LibraryGroup(id: "g1", name: "Natal")]
        )
        var back = try LibraryData.decode(lib.encoded())
        // A chave interna das seções não vai para o arquivo.
        back.songs[0].content = song.content
        #expect(back == lib)
    }

    @Test func planSeparatesNewIdenticalAndConflicts() {
        let existing = [Self.song("a", "Canção"), Self.song("b", "Outra")]
        let changed = ChordSheetTextParser.parse("C   F\nOutra letra").content
        let backup = LibraryData(songs: [
            Self.song("x", "CANÇÃO"),                    // mesmo título e artista, mesma cifra
            Self.song("b", "Outra", body: changed),      // mesmo id, cifra diferente
            Self.song("n", "Nova"),
            Self.song("n", "Nova repetida"),             // id repetido no arquivo: vale a primeira
        ])
        let plan = BackupPlanner.plan(backup, existing: existing)
        #expect(plan.newSongs.map(\.id) == ["n"])
        #expect(plan.identical.map(\.existing.id) == ["a"])
        #expect(plan.conflicts.map(\.existing.id) == ["b"])
    }

    @Test func mergeRemapsSetlistsForEachStrategy() {
        let changed = ChordSheetTextParser.parse("C   F\nOutra letra").content
        let library = LibraryData(songs: [Self.song("a", "Canção")])
        let backup = LibraryData(
            songs: [Self.song("z", "Canção", body: changed), Self.song("n", "Nova")],
            setlists: [SetlistData(id: "r", name: "Culto", items: [
                SetlistItem(.song("z")), SetlistItem(.song("n")), SetlistItem(.song("sumiu")), SetlistItem(.score("p")),
            ])],
            scores: [Score(id: "p", title: "PDF")]
        )
        var ids = 0
        let next = { ids += 1; return "novo\(ids)" }

        let skip = BackupPlanner.merge(backup, into: library, strategy: .skip, newId: next)
        #expect(skip.library.songs.map(\.id) == ["a", "n"])
        #expect(skip.library.songs[0].content == library.songs[0].content)
        #expect(skip.library.setlists[0].items.map(\.kind) == [.song("a"), .song("n"), .score("p")])
        #expect(skip.newScoreIds == ["p"])

        let replace = BackupPlanner.merge(backup, into: library, strategy: .replace, newId: next)
        #expect(replace.library.songs.map(\.id) == ["a", "n"])
        #expect(replace.library.songs[0].content == changed)
        #expect(replace.replacedSongs == 1)

        let both = BackupPlanner.merge(backup, into: library, strategy: .keepBoth, newId: next)
        #expect(both.library.songs.map(\.id) == ["a", "n", "novo1"])
        #expect(both.library.setlists[0].items.first?.kind == .song("novo1"))

        // Restaurar de novo não duplica nada.
        let again = BackupPlanner.merge(backup, into: skip.library, strategy: .skip, newId: next)
        #expect(again.library.songs.count == 2 && again.library.setlists.count == 1 && again.newScoreIds.isEmpty)
    }

    @Test func zipBackupRoundTripWithPdf() throws {
        let files = LibraryFiles(root: try Self.tempDir())
        try FileManager.default.createDirectory(at: files.scoresDir, withIntermediateDirectories: true)
        let pdf = Data((0..<200_000).map { UInt8($0 % 251) })
        try pdf.write(to: files.pdfURL("p1"))
        let lib = LibraryData(songs: [Self.song("s1", "Canção")], scores: [Score(id: "p1", title: "PDF")])
        try files.save(lib)
        #expect(try files.load().songs.map(\.id) == ["s1"])

        let zip = try files.makeBackup(lib, now: Date(timeIntervalSince1970: 0))
        #expect(zip.lastPathComponent.hasPrefix("backup-19"))

        let other = LibraryFiles(root: try Self.tempDir())
        let opened = try other.openBackup(zip)
        #expect(opened.data.songs.map(\.id) == ["s1"])
        let merge = try other.restore(opened, into: try other.load(), strategy: .skip)
        #expect(merge.addedSongs == 1)
        #expect(try Data(contentsOf: other.pdfURL("p1")) == pdf)
        #expect(try other.load().scores.map(\.id) == ["p1"])
    }

    @Test func keepsOnlyLastFiveBackups() throws {
        let files = LibraryFiles(root: try Self.tempDir())
        for minute in 0..<7 {
            _ = try files.makeBackup(LibraryData(), now: Date(timeIntervalSince1970: Double(minute * 60)))
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: files.backupsDir.path).sorted()
        #expect(names.count == 5)
        #expect(names.first?.hasSuffix("0002.zip") == true)
    }

    @Test func opensOldJsonOnlyBackup() throws {
        let dir = try Self.tempDir()
        let url = dir.appendingPathComponent("antigo.json")
        try LibraryData(songs: [Self.song("s1", "Canção")]).encoded().write(to: url)
        let opened = try LibraryFiles(root: dir).openBackup(url)
        #expect(opened.data.songs.count == 1)
    }

    @Test func rejectsUnsafeZipEntryNames() {
        #expect(LibraryFiles.allowedEntry.matches("scores/abc-1.pdf"))
        #expect(!LibraryFiles.allowedEntry.matches("../library.json"))
        #expect(!LibraryFiles.allowedEntry.matches("scores/../../x.pdf"))
        #expect(!LibraryFiles.allowedEntry.matches("memos/s1/a.m4a"))
    }
}

@Suite struct MemoBackupTests {
    @Test func memosTravelInTheZip() throws {
        let files = LibraryFiles(root: try BackupTests.tempDir())
        try FileManager.default.createDirectory(at: files.memosDir("s1"), withIntermediateDirectories: true)
        let audio = Data((0..<5000).map { UInt8($0 % 200) })
        try audio.write(to: files.memosDir("s1").appendingPathComponent("memo-20261218-101500.m4a"))
        let lib = LibraryData(songs: [BackupTests.song("s1", "Canção")])
        let zip = try files.makeBackup(lib, now: Date(timeIntervalSince1970: 0))

        let other = LibraryFiles(root: try BackupTests.tempDir())
        let merge = try other.restore(try other.openBackup(zip), into: LibraryData(), strategy: .skip)
        #expect(merge.songIdMap == ["s1": "s1"])
        #expect(other.memos("s1").count == 1)
        #expect(try Data(contentsOf: other.memos("s1")[0]) == audio)
    }

    @Test func memosFollowRenamedSong() throws {
        let files = LibraryFiles(root: try BackupTests.tempDir())
        try FileManager.default.createDirectory(at: files.memosDir("s1"), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: files.memosDir("s1").appendingPathComponent("memo-1.m4a"))
        let changed = ChordSheetTextParser.parse("C   F\nOutra letra").content
        let zip = try files.makeBackup(LibraryData(songs: [BackupTests.song("s1", "Canção")]), now: Date(timeIntervalSince1970: 0))

        let other = LibraryFiles(root: try BackupTests.tempDir())
        let existing = LibraryData(songs: [BackupTests.song("x", "Canção", body: changed)])
        let merge = try other.restore(try other.openBackup(zip), into: existing, strategy: .keepBoth)
        let newId = try #require(merge.songIdMap["s1"])
        #expect(newId != "x" && other.memos(newId).count == 1 && other.memos("x").isEmpty)
    }

    @Test func memoEntryNamesAreValidated() {
        #expect(LibraryFiles.allowedEntry.matches("memos/abc-1/memo-1765411200000.m4a"))
        #expect(!LibraryFiles.allowedEntry.matches("memos/../memo-1.m4a"))
        #expect(!LibraryFiles.allowedEntry.matches("memos/abc/x.m4a"))
    }
}
