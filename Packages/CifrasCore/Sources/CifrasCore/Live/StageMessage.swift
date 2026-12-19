import Foundation

/// O que o aparelho que conduz está mostrando agora (palco sincronizado); os que seguem desenham igual.
/// Mesmo JSON do app Android, uma mensagem por linha.
public struct StageMessage: Sendable, Equatable, Codable {
    public var title = ""
    public var artist = ""
    /// Tom em que está sendo tocada.
    public var key: String?
    /// "Capo 2" e parecidos.
    public var info: String?
    /// Cifra já no tom e capo de quem conduz; nula quando é partitura.
    public var content: SongContent?
    /// Partitura: título e página aberta (a partir de 0).
    public var scoreTitle: String?
    public var page: Int?
    /// Quanto da música já rolou, de 0 a 1.
    public var scroll = 0.0
    /// "3/12 · Culto de domingo" quando é um repertório.
    public var position: String?

    public init(title: String = "", artist: String = "", key: String? = nil, info: String? = nil,
                content: SongContent? = nil, scoreTitle: String? = nil, page: Int? = nil,
                scroll: Double = 0, position: String? = nil) {
        self.title = title; self.artist = artist; self.key = key; self.info = info; self.content = content
        self.scoreTitle = scoreTitle; self.page = page; self.scroll = scroll; self.position = position
    }

    enum CodingKeys: String, CodingKey { case title, artist, key, info, content, scoreTitle, page, scroll, position }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? ""
        key = try c.decodeIfPresent(String.self, forKey: .key)
        info = try c.decodeIfPresent(String.self, forKey: .info)
        content = try c.decodeIfPresent(SongContent.self, forKey: .content)
        scoreTitle = try c.decodeIfPresent(String.self, forKey: .scoreTitle)
        page = try c.decodeIfPresent(Int.self, forKey: .page)
        scroll = try c.decodeIfPresent(Double.self, forKey: .scroll) ?? 0
        position = try c.decodeIfPresent(String.self, forKey: .position)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encode(artist, forKey: .artist)
        try c.encodeIfPresent(key, forKey: .key)
        try c.encodeIfPresent(info, forKey: .info)
        try c.encodeIfPresent(content, forKey: .content)
        try c.encodeIfPresent(scoreTitle, forKey: .scoreTitle)
        try c.encodeIfPresent(page, forKey: .page)
        try c.encode(scroll, forKey: .scroll)
        try c.encodeIfPresent(position, forKey: .position)
    }

    /// Uma linha de JSON terminada em `\n`.
    public func line() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return try encoder.encode(self) + Data([10])
    }

    public static func decode(line: Data) -> StageMessage? { try? JSONDecoder().decode(StageMessage.self, from: line) }
}

/// Junta os pedaços que chegam pela conexão e entrega cada linha completa.
public struct StageLineBuffer: Sendable {
    private var pending = Data()
    public init() {}

    public mutating func append(_ data: Data) -> [Data] {
        pending += data
        var lines: [Data] = []
        while let end = pending.firstIndex(of: 10) {
            let line = pending[pending.startIndex..<end]
            if !line.isEmpty { lines.append(Data(line)) }
            pending = Data(pending[pending.index(after: end)...])
        }
        return lines
    }
}

public enum StageAddress {
    public static let serviceType = "_cifraspalco._tcp"

    /// "192.168.0.12:41234" → endereço e porta (1 a 65535).
    public static func parse(_ text: String) -> (host: String, port: Int)? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, let port = Int(parts[1]), (1...65535).contains(port) else { return nil }
        return (String(parts[0]), port)
    }
}
