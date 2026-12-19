import Testing
@testable import CifrasCore

@Suite struct LibraryEditingTests {
    @Test func markPlayedCountsOncePer30Minutes() {
        var s = Song(title: "A")
        s.markPlayed(at: 1_000_000)
        s.markPlayed(at: 1_000_000 + 29 * 60_000)
        #expect(s.playCount == 1)
        s.markPlayed(at: 1_000_000 + 29 * 60_000 + 1_800_001)
        #expect(s.playCount == 2)
        #expect(s.lastOpenedAt == s.lastPlayedAt)
    }

    @Test func summaryHasSearchTextAndChords() {
        let s = Song(title: "Canção", artist: "Banda", content: ChordSheetTextParser.parse("G   D\nLetra aqui").content)
        #expect(s.summary.chords == ["G", "D"])
        #expect(s.summary.searchText.contains("cancao"))
        #expect(s.summary.searchText.contains("letra"))
    }

    @Test func deletingFolderRemovesSubfoldersAndLinks() {
        var song = Song(id: "s", title: "A")
        song.folderIds = ["sub", "other"]
        var lib = LibraryData(songs: [song], folders: [
            Folder(id: "top", name: "Top"), Folder(id: "sub", name: "Sub", parentId: "top"), Folder(id: "other", name: "O"),
        ])
        lib.deleteFolder("top")
        #expect(lib.folders.map(\.id) == ["other"])
        #expect(lib.songs[0].folderIds == ["other"])
        #expect(lib.folderLinks.songsIn("other") == ["s"])
    }

    @Test func deletingSongsCleansSetlistsAndVersions() {
        var version = Song(id: "v", title: "A")
        version.versionGroup = "main"
        var lib = LibraryData(songs: [Song(id: "main", title: "A"), version],
                              setlists: [SetlistData(name: "R", items: [SetlistItem(.song("main")), SetlistItem(.separator("x"))])])
        lib.deleteSongs(["main"])
        #expect(lib.songs.map(\.id) == ["v"] && lib.songs[0].versionGroup == nil)
        #expect(lib.setlists[0].items.map(\.kind) == [.separator("x")])
    }

    @Test func groupsAndFolders() {
        var lib = LibraryData(songs: [Song(id: "a", title: "A"), Song(id: "b", title: "B")], groups: [LibraryGroup(id: "g", name: "Natal")])
        lib.setGroup(["a"], groupId: "g")
        lib.addSongs(["a", "b"], toFolder: "f")
        lib.addSongs(["a"], toFolder: "f")
        lib.removeSongs(["b"], fromFolder: "f")
        #expect(lib.songs[0].folderIds == ["f"] && lib.songs[1].folderIds.isEmpty)
        lib.deleteGroup("g")
        #expect(lib.groups.isEmpty && lib.songs[0].groupId == nil)
    }
}

@Suite struct LyricsOnlyTests {
    @Test func dropsChordsAndTabs() {
        let c = ChordSheetTextParser.parse("[Intro] G D\n\nG      D\nCanto alto\nE|---3---|").content.lyricsOnly
        let lines = ChordSheetFormatter.format(c).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines.contains("Canto alto"))
        #expect(!lines.contains { $0.contains("G") || $0.contains("|") })
    }
}

@Suite struct ImportSongTests {
    @Test func replaceKeepsIdentityAndStats() {
        var old = Song(id: "x", title: "Canção", artist: "Banda")
        old.isFavorite = true; old.playCount = 7; old.notes = "entrar no 4"; old.folderIds = ["f"]; old.createdAt = 5
        let draft = TextImporter.import("Canção\nBanda\nTom: G\n\n[Refrão]\nG   D\nCanto alto")
        let s = draft.makeSong(previous: old, now: 99)
        #expect(s.id == "x" && s.isFavorite && s.playCount == 7 && s.notes == "entrar no 4")
        #expect(s.folderIds == ["f"] && s.createdAt == 5 && s.updatedAt == 99)
        #expect(s.originalKey == "G" && !s.content.isEmpty)
    }

    @Test func newVersionPointsToMainSong() {
        let s = ImportDraft(title: " Nova ", body: "G\nletra").makeSong(versionOf: "main", now: 1, newId: "n")
        #expect(s.id == "n" && s.title == "Nova" && s.versionGroup == "main" && s.versionName == "Importada")
    }
}

@Suite struct SetlistEditingTests {
    func library() -> LibraryData {
        var a = Song(id: "a", title: "A"); a.durationSeconds = 180; a.transposeSteps = 2
        var b = Song(id: "b", title: "B"); b.folderIds = ["f"]; b.versionGroup = "a"; b.groupId = "g"
        return LibraryData(songs: [a, b, Song(id: "c", title: "C")],
                           setlists: [SetlistData(id: "r", name: "Culto", items: [
                               SetlistItem(.separator("Louvor")), SetlistItem(.song("a"), transposeSteps: -1, note: "x"),
                               SetlistItem(.song("b")), SetlistItem(.song("sumiu")), SetlistItem(.score("p")),
                           ])],
                           scores: [Score(id: "p", title: "PDF")])
    }

    @Test func summaryCountsAndTimes() {
        let s = library().setlists[0].summary(in: library())
        #expect(s.songCount == 3 && s.totalSeconds == 180 && s.untimed == 2)
    }

    @Test func entriesSkipMissingAndKeepOverrides() {
        let e = library().setlists[0].entries(in: library())
        #expect(e.map(\.title) == ["Louvor", "A", "B", "PDF"])
        #expect(e[0].isSeparator && e[1].playedSteps == -1 && e[2].playedSteps == 0 && e[1].note == "x")
        #expect(e[3].isScore)
    }

    @Test func addingAndMissingOnly() {
        var lib = library()
        #expect(lib.alreadyInSetlist("r", songIds: ["a", "c"]) == ["a"])
        lib.addToSetlist("r", songIds: ["a", "c"], onlyMissing: true, now: 9)
        #expect(lib.setlists[0].items.count == 6 && lib.setlists[0].updatedAt == 9)
        lib.addToSetlist("r", songIds: ["a"], now: 10)
        #expect(lib.setlists[0].items.count == 7)
        #expect(lib.alreadyInSetlist("r", songIds: ["score:p", "score:q"]) == ["score:p"])
        lib.addToSetlist("r", songIds: ["score:q"], now: 11)
        #expect(lib.setlists[0].items.last?.kind == .score("q"))
    }

    @Test func duplicateAndShare() {
        var lib = library()
        lib.duplicateSetlist("r", newId: "r2", now: 5)
        #expect(lib.setlists.last?.name == "Culto (cópia)" && lib.setlists.last?.items.count == 5)
        let share = lib.shareable(setlist: "r")!
        #expect(share.songs.map(\.id).sorted() == ["a", "b"] && share.setlists.count == 1 && share.folders.isEmpty)
        #expect(share.songs.allSatisfy { $0.versionGroup == nil && $0.groupId == nil && $0.folderIds.isEmpty })
        #expect(share.scores.map(\.id) == ["p"])
    }

    @Test func playQueueMapsItemIndexes() {
        let q = library().playQueue(setlist: "r")
        #expect(q.songIds == ["a", "b", "score:p"] && q.itemIndexes == [1, 2, 4])
        #expect(QueueId.scoreId("score:p") == "p" && QueueId.scoreId("p") == nil)
    }
}
