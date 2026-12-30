import Testing
@testable import CifrasCore

@Suite struct LayoutTests {
    static let song = ChordSheetTextParser.parse("""
    [Verso 1]
    G      D
    Linha um
    Em     C
    Linha dois

    [Refrão]
    C      D
    Linha três
    G      Em
    Linha quatro

    [Ponte]
    Am     D
    Linha cinco
    E|--3--|
    """).content

    @Test func columnsSplitBetweenSections() {
        let cols = SheetColumns.split(Self.song, columns: 2)
        #expect(cols.count == 2)
        #expect(cols.flatMap(\.sections).map(\.label) == ["Verso 1", "Refrão", "Ponte"])
        #expect(SheetColumns.split(Self.song, columns: 1) == [Self.song])
    }

    @Test func columnsNeverLoseLines() {
        for n in 1...3 {
            let total = SheetColumns.split(Self.song, columns: n).flatMap(\.sections).flatMap(\.lines).filter { !$0.isBlank }.count
            #expect(total == Self.song.sections.flatMap(\.lines).filter { !$0.isBlank }.count)
        }
    }

    @Test func tabsRemovedForColumns() {
        let tabOnly = ChordSheetTextParser.parse("[Solo]\nE|--3--|\nB|--1--|\n\n[Verso]\nG\nOi").content
        let c = SheetColumns.withoutTabs(tabOnly)
        #expect(c.sections.map(\.label) == ["Verso"])
        let noTabs = SheetColumns.withoutTabs(Self.song).sections.flatMap(\.lines).contains { $0.isTab }
        #expect(!noTabs)
    }

    @Test func folding() {
        let keyed = SectionFolding.keyed(Self.song)
        let folded = SectionFolding.fold(keyed, collapsed: [1])
        #expect(folded.sections[1].lines.isEmpty)
        #expect(!folded.sections[0].lines.isEmpty)
        #expect(SectionFolding.encode([3, 1]) == "1,3")
        #expect(SectionFolding.encode([]) == nil)
        #expect(SectionFolding.decode("1, 3,x,-2") == [1, 3])
        #expect(SectionFolding.rename(Self.song, index: 0, label: "  Estrofe ").sections[0].label == "Estrofe")
        #expect(SectionFolding.rename(Self.song, index: 0, label: " ").sections[0].label == "Verso 1")
    }

    @Test func setlistGroups() {
        let today: Int64 = 20_000
        let lists = [
            Setlist(id: "a", name: "Culto domingo", songCount: 3, eventDate: today + 3),
            Setlist(id: "b", name: "Ensaio", songCount: 2, eventDate: today),
            Setlist(id: "c", name: "Natal", songCount: 5),
            Setlist(id: "d", name: "Páscoa", songCount: 1, eventDate: today - 10),
            Setlist(id: "e", name: "Ação de graças", songCount: 1, eventDate: today - 1),
        ]
        let g = SetlistGroups.of(lists, today: today)
        #expect(g.upcoming.map(\.id) == ["b", "a"])
        #expect(g.undated.map(\.id) == ["c"])
        #expect(g.archived.map(\.id) == ["e", "d"])
        #expect(SetlistGroups.of(lists, today: today, query: "PASCOA").archived.map(\.id) == ["d"])
        #expect(SetlistGroups.duration(3900) == "1h 05min")
        #expect(SetlistGroups.duration(2700) == "45 min")
        #expect(SetlistGroups.duration(0) == nil)
        #expect(LibrarySearch.upcomingEvents(lists, today: today).map(\.id) == ["b", "a"])
    }
}

@Suite struct LibraryTests {
    static func song(_ id: String, _ title: String, _ artist: String = "", lyrics: String = "", plays: Int = 0) -> SongSummary {
        var s = SongSummary(id: id, title: title, artist: artist)
        s.searchText = " " + TextNormalizer.normalize("\(title) \(artist) \(lyrics)") + " "
        s.playCount = plays
        return s
    }

    @Test func searchWordsAndTitleFirst() {
        let songs = [
            Self.song("1", "Oceanos", "Hillsong", lyrics: "tu me chamas sobre as águas"),
            Self.song("2", "Águas Purificadoras", "Diante do Trono"),
            Self.song("3", "Outra", "X", lyrics: "nada a ver"),
        ]
        var f = LibraryFilters()
        f.query = "aguas"
        #expect(LibrarySearch.filter(songs, f).map(\.id) == ["2", "1"])
        f.query = "chamas oceanos"
        #expect(LibrarySearch.filter(songs, f).map(\.id) == ["1"])
    }

    @Test func sortOrders() {
        let songs = [Self.song("1", "Bem", "Zeca", plays: 1), Self.song("2", "Água", "", plays: 5), Self.song("3", "Céu", "Ana", plays: 1)]
        var f = LibraryFilters()
        #expect(LibrarySearch.filter(songs, f).map(\.id) == ["2", "1", "3"])
        f.sort = .artist
        #expect(LibrarySearch.filter(songs, f).map(\.id) == ["3", "1", "2"])
        f.sort = .mostPlayed
        #expect(LibrarySearch.filter(songs, f).map(\.id) == ["2", "1", "3"])
        #expect(LibrarySearch.mostPlayed(songs, limit: 2).map(\.id) == ["2", "1"])
    }

    @Test func versionsAndGroups() {
        var v = Self.song("2", "Santo (acústica)")
        v.versionGroup = "1"
        var orphan = Self.song("4", "Órfã")
        orphan.versionGroup = "sumiu"
        let songs = [Self.song("1", "Santo"), v, Self.song("3", "Outra"), orphan]
        #expect(LibrarySearch.mainVersions(songs).map(\.id) == ["1", "3", "4"])
        #expect(LibrarySearch.versionCounts(songs) == ["1": 2])

        var a = Self.song("a", "A"); a.groupId = "g2"
        var b = Self.song("b", "B"); b.groupId = "velho"
        let c = Self.song("c", "C")
        let groups = [LibraryGroup(id: "g1", name: "Natal"), LibraryGroup(id: "g2", name: "Louvor", position: 1)]
        let sections = LibrarySearch.grouped([a, b, c], groups: groups, groupOf: \.groupId)
        #expect(sections.map { $0.0?.id } == ["g2", nil])
        #expect(sections[1].1.map(\.id) == ["b", "c"])
    }

    @Test func keysAndArtists() {
        var a = Self.song("1", "A"); a.originalKey = "am"
        var b = Self.song("2", "B"); b.originalKey = "G"
        var c = Self.song("3", "C"); c.originalKey = "C"
        #expect(LibrarySearch.keys(of: [a, b, c]) == ["C", "G", "Am"])
        #expect(LibrarySearch.artists(of: ["Ana", " ana ", "Ábaco", ""]) == ["Ábaco", "Ana"])
    }

    @Test func folderTree() {
        let tree = FolderTree([
            Folder(id: "louvor", name: "Louvor"),
            Folder(id: "natal", name: "Natal", parentId: "louvor"),
            Folder(id: "coral", name: "Coral", parentId: "natal"),
            Folder(id: "avulsas", name: "Avulsas"),
        ])
        #expect(tree.path("coral").map(\.id) == ["louvor", "natal", "coral"])
        #expect(tree.children(nil).map(\.id) == ["avulsas", "louvor"])
        #expect(Set(tree.descendants("louvor")) == ["louvor", "natal", "coral"])
        #expect(!tree.canMove("louvor", to: "coral"))
        #expect(tree.canMove("coral", to: nil))
        #expect(tree.flattened().map(\.id) == ["avulsas", "louvor", "natal", "coral"])
        let links = FolderLinks(songs: ["natal": ["s1"], "coral": ["s2"]])
        #expect(links.songsUnder(tree, "louvor") == ["s1", "s2"])
    }
}
