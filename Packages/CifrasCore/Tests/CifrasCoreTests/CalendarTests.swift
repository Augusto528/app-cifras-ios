import Foundation
import Testing
@testable import CifrasCore

@Suite struct CalendarTests {
    // 23/12/2026 (quarta) = 20810 dias desde 1970-01-01.
    @Test func monthInWholeWeeksFromSunday() {
        let m = CalendarMonth(containing: 20810)
        #expect(m == CalendarMonth(year: 2026, month: 12))
        #expect(CalendarMonth.weekday(20810) == 3 && CalendarMonth.dayOfMonth(20810) == 23)
        #expect(m.days.count == 35 && m.days.first == 20786 && CalendarMonth.dayOfMonth(m.days[0]) == 29)
        #expect(m.days.allSatisfy { CalendarMonth.weekday($0) == CalendarMonth.weekday(m.days[0]) + ($0 - m.days[0]) % 7 })
        #expect(m.adding(1) == CalendarMonth(year: 2027, month: 1) && m.adding(-12) == CalendarMonth(year: 2025, month: 12))
        // Fevereiro de 2026 começa no domingo e acaba no sábado: 4 semanas exatas.
        #expect(CalendarMonth(year: 2026, month: 2).days.count == 28)
        #expect(m.contains(20818) && !m.contains(20819))
    }

    func library() -> LibraryData {
        LibraryData(setlists: [SetlistData(id: "r", name: "Culto", eventDate: 100), SetlistData(id: "x", name: "Sem data")])
    }

    @Test func eventsPutTheShowBeforeRehearsals() {
        var lib = library()
        lib.saveRehearsal(Rehearsal(id: "a", day: 100), setlistId: nil)
        lib.saveRehearsal(Rehearsal(id: "b", day: 99, title: "19h"), setlistId: "r")
        let e = lib.calendarEvents
        #expect(e.map(\.title) == ["Culto", "Culto", "Ensaio"])
        #expect(e.map(\.isRehearsal) == [true, false, true] && e[0].note == "19h" && e[2].setlistId == nil)
    }

    @Test func movingARehearsalToAnotherSetlistDoesNotDuplicate() {
        var lib = library()
        lib.saveRehearsal(Rehearsal(id: "a", day: 5), setlistId: nil)
        lib.saveRehearsal(Rehearsal(id: "a", day: 6), setlistId: "r")
        #expect(lib.rehearsals.isEmpty && lib.rehearsal("a")?.setlistId == "r" && lib.rehearsal("a")?.rehearsal.day == 6)
        lib.duplicateSetlist("r", newId: "r2", now: 1)
        #expect(lib.setlist("r2")?.rehearsals.isEmpty == true)
        lib.deleteRehearsal("a")
        #expect(lib.rehearsal("a") == nil)
    }

    @Test func backupKeepsRehearsalsInTheAndroidFormat() throws {
        let json = """
        {"format":"cifras-backup","formatVersion":1,"setlists":[{"id":"r","name":"Culto","rehearsals":[{"id":"a","day":20809,"title":"19h"}]}],
         "rehearsals":[{"id":"b","day":20800}]}
        """
        let data = try LibraryData.decode(Data(json.utf8))
        #expect(data.setlists[0].rehearsals == [Rehearsal(id: "a", day: 20809, title: "19h")])
        #expect(data.rehearsals == [Rehearsal(id: "b", day: 20800)])
        #expect(try LibraryData.decode(data.encoded()) == data)
        // Restaurar duas vezes não duplica; o avulso não vai no repertório compartilhado.
        let once = BackupPlanner.merge(data, into: LibraryData(), strategy: .skip).library
        #expect(BackupPlanner.merge(data, into: once, strategy: .skip).library.rehearsals.count == 1)
        #expect(once.shareable(setlist: "r")?.rehearsals.isEmpty == true && once.shareable(setlist: "r")?.setlists[0].rehearsals.count == 1)
    }

    /// O Android lê as partes recolhidas como lista de números; texto faria o arquivo inteiro ser recusado.
    @Test func collapsedSectionsAreWrittenAsNumbers() throws {
        let lib = LibraryData(setlists: [SetlistData(id: "r", name: "x", items: [SetlistItem(.song("s"), collapsed: [1, 3])])])
        #expect(String(decoding: try lib.encoded(), as: UTF8.self).contains(#""collapsed":[1,3]"#))
        #expect(try LibraryData.decode(lib.encoded()) == lib)
    }

    @Test func activeSetlistsAndCountdown() {
        let all = [Setlist(id: "old", name: "A", eventDate: 9), Setlist(id: "none", name: "B"), Setlist(id: "today", name: "C", eventDate: 10)]
        #expect(SetlistGroups.active(all, today: 10).map(\.id) == ["today", "none"])
        #expect(SetlistGroups.countdown(19, today: 10) == "Faltam 9 dias")
        #expect(SetlistGroups.countdown(11, today: 10) == nil && SetlistGroups.countdown(3, today: 10) == nil)
    }
}
