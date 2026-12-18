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
