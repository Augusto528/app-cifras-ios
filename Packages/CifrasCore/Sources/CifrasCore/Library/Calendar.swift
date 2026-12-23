import Foundation

/// Ensaio marcado no calendário. O dia é um número (dias desde 1970-01-01, data local), sem hora.
public struct Rehearsal: Sendable, Equatable, Identifiable, Codable {
    public var id: String
    public var day: Int64
    /// Nome do ensaio avulso, ou a observação do ensaio de repertório ("19h na igreja").
    public var title: String

    public init(id: String = UUID().uuidString, day: Int64, title: String = "") {
        self.id = id; self.day = day; self.title = title
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), day: try c.decode(Int64.self, forKey: .day), title: try c.get(.title, ""))
    }
}

/// O que aparece num dia do calendário: a data de um repertório (tocada) ou um ensaio.
public struct CalendarEvent: Sendable, Equatable, Identifiable {
    public var day: Int64
    /// Nome do repertório, ou o título do ensaio avulso.
    public var title: String
    public var setlistId: String?
    /// Presente quando é um ensaio.
    public var rehearsalId: String?
    /// Observação do ensaio de repertório.
    public var note = ""

    public var isRehearsal: Bool { rehearsalId != nil }
    public var id: String { rehearsalId ?? setlistId ?? "" }
}

/// Um mês do calendário; as contas são em UTC, sobre dias inteiros, para o fuso não deslocar nada.
public struct CalendarMonth: Sendable, Equatable, Hashable {
    public let year: Int
    public let month: Int

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }()

    /// Mês em que cai o dia (dias desde 1970-01-01).
    public init(containing day: Int64) {
        let p = Self.utc.dateComponents([.year, .month], from: Date(timeIntervalSince1970: Double(day) * 86400))
        year = p.year!; month = p.month!
    }

    public init(year: Int, month: Int) { self.year = year; self.month = month }

    public func adding(_ months: Int) -> CalendarMonth {
        let n = year * 12 + month - 1 + months
        return CalendarMonth(year: n / 12, month: n % 12 + 1)
    }

    public var firstDay: Int64 {
        Int64(Self.utc.date(from: DateComponents(year: year, month: month, day: 1))!.timeIntervalSince1970 / 86400)
    }
    public var lastDay: Int64 { adding(1).firstDay - 1 }
    public func contains(_ day: Int64) -> Bool { (firstDay...lastDay).contains(day) }

    /// 0 = domingo … 6 = sábado (1970-01-01 foi uma quinta).
    public static func weekday(_ day: Int64) -> Int64 { ((day + 4) % 7 + 7) % 7 }

    /// Dias mostrados, em semanas inteiras de domingo a sábado.
    public var days: [Int64] {
        Array((firstDay - Self.weekday(firstDay))...(lastDay + 6 - Self.weekday(lastDay)))
    }

    /// Dia do mês (1 a 31) de um dia qualquer.
    public static func dayOfMonth(_ day: Int64) -> Int { Int(day - CalendarMonth(containing: day).firstDay) + 1 }
}

extension LibraryData {
    /// Tocadas (datas dos repertórios) e ensaios, por dia; no mesmo dia a tocada vem antes.
    public var calendarEvents: [CalendarEvent] {
        var out: [CalendarEvent] = []
        for s in setlists {
            if let day = s.eventDate { out.append(CalendarEvent(day: day, title: s.name, setlistId: s.id)) }
            out += s.rehearsals.map { CalendarEvent(day: $0.day, title: s.name, setlistId: s.id, rehearsalId: $0.id, note: $0.title) }
        }
        out += rehearsals.map { CalendarEvent(day: $0.day, title: $0.title.isBlank ? "Ensaio" : $0.title, rehearsalId: $0.id) }
        return out.sorted {
            ($0.day, $0.isRehearsal ? 1 : 0, TextNormalizer.normalize($0.title)) < ($1.day, $1.isRehearsal ? 1 : 0, TextNormalizer.normalize($1.title))
        }
    }

    /// O ensaio e o repertório dele (nulo = avulso).
    public func rehearsal(_ id: String) -> (rehearsal: Rehearsal, setlistId: String?)? {
        if let r = rehearsals.first(where: { $0.id == id }) { return (r, nil) }
        for s in setlists { if let r = s.rehearsals.first(where: { $0.id == id }) { return (r, s.id) } }
        return nil
    }

    /// Cria ou atualiza o ensaio; com `setlistId` ele fica no repertório, sem ele é avulso.
    public mutating func saveRehearsal(_ r: Rehearsal, setlistId: String?) {
        deleteRehearsal(r.id)
        if let i = setlists.firstIndex(where: { $0.id == setlistId }) { setlists[i].rehearsals.append(r) } else { rehearsals.append(r) }
    }

    public mutating func deleteRehearsal(_ id: String) {
        rehearsals.removeAll { $0.id == id }
        for i in setlists.indices { setlists[i].rehearsals.removeAll { $0.id == id } }
    }
}
