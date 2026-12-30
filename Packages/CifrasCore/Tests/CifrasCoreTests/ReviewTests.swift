import Foundation
import Testing
@testable import CifrasCore

/// Erros achados na revisão de 30/12: cada teste falhava antes da correção.
@Suite struct ReviewTests {
    @Test func missingVersionIsRestoredNextToItsMain() {
        let main = BackupTests.song("m", "Canção")
        var version = BackupTests.song("v", "Canção", body: ChordSheetTextParser.parse("[Verso]\nA E\noutra").content)
        version.versionGroup = "m"; version.versionName = "Acústica"
        let backup = LibraryData(songs: [main, version])
        for strategy in ConflictStrategy.allCases {
            let out = BackupPlanner.merge(backup, into: LibraryData(songs: [main]), strategy: strategy).library
            #expect(out.songs.map(\.id) == ["m", "v"])
            #expect(out.songs[0].content == main.content && out.songs[0].versionGroup == nil)
            #expect(out.songs[1].versionGroup == "m")
        }
    }

    @Test func replacingFromSharedSetlistKeepsOrganization() throws {
        var mine = BackupTests.song("a", "Canção")
        mine.folderIds = ["f"]; mine.groupId = "g"; mine.audioFile = "a.mp3"
        var library = LibraryData(songs: [mine], folders: [Folder(id: "f", name: "Missa")])
        library.groups = [LibraryGroup(id: "g", name: "Louvor")]
        let received = BackupTests.song("b", "Canção", body: ChordSheetTextParser.parse("A E\noutra").content)
        let out = BackupPlanner.merge(LibraryData(songs: [received]), into: library, strategy: .replace).library
        let s = try #require(out.songs.first)
        #expect(out.songs.count == 1 && s.content == received.content)
        #expect(s.folderIds == ["f"] && s.groupId == "g" && s.audioFile == "a.mp3")
    }

    @Test func foldedSongDoesNotVanishInColumns() {
        let one = SectionFolding.keyed(ChordSheetTextParser.parse("[Refrão]\nG   D\nCanto alto").content)
        let two = SectionFolding.keyed(ChordSheetTextParser.parse("[Verso]\nG\num\n\n[Refrão]\nG\ndois").content)
        for (content, keys) in [(one, [0]), (two, [0, 1])] {
            for columns in 1...3 {
                let parts = SheetColumns.split(SectionFolding.fold(content, collapsed: Set(keys)), columns: columns)
                #expect(parts.flatMap(\.sections).map(\.key) == keys)
            }
        }
    }

    @Test func inlineHeaderAfterChordsStartsSection() {
        let c = ChordSheetTextParser.parse("[Verso]\nG D\nSolo: A E").content
        #expect(c.sections.map(\.label) == ["Verso", "Solo"])
    }

    @Test func sharedSetlistCarriesLinkedScore() throws {
        var song = BackupTests.song("s", "Canção"); song.scoreId = "p"
        var library = LibraryData(songs: [song], setlists: [SetlistData(id: "r", name: "Culto", items: [SetlistItem(.song("s"))])])
        library.scores = [Score(id: "p", title: "Canção"), Score(id: "x", title: "Outra")]
        #expect(library.shareable(setlist: "r")?.scores.map(\.id) == ["p"])
    }

    @Test func replacingOnImportKeepsAudioAndInk() {
        var old = BackupTests.song("s", "Canção")
        old.audioFile = "s.mp3"; old.ink = SongInk(layouts: ["1": [InkStroke(color: 1, width: 1, points: [0, 0])]])
        let new = ImportDraft(title: "Canção", body: "A E\noutra").makeSong(previous: old, now: 1)
        #expect(new.audioFile == "s.mp3" && new.ink == old.ink)
    }

    @Test func recoversFromBrokenLibraryAndMissingPdf() throws {
        let files = LibraryFiles(root: try BackupTests.tempDir())
        var library = LibraryData(songs: [BackupTests.song("s", "Canção")])
        library.scores = [Score(id: "p", title: "Partitura")]
        try FileManager.default.createDirectory(at: files.scoresDir, withIntermediateDirectories: true)
        try Data("pdf".utf8).write(to: files.pdfURL("p"))
        try files.save(library)
        let zip = try files.makeBackup(library)
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.backupsDir.path) == [zip.lastPathComponent])

        try FileManager.default.removeItem(at: files.pdfURL("p"))
        _ = try files.restore(files.openBackup(zip), into: library, strategy: .skip)
        #expect(FileManager.default.fileExists(atPath: files.pdfURL("p").path))

        try Data("{quebrado".utf8).write(to: files.libraryURL)
        #expect(throws: (any Error).self) { try files.load() }
        #expect(try files.recover().songs.map(\.id) == ["s"])
        #expect(try files.load().songs.map(\.id) == ["s"])
    }
}
