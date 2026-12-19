/// Um traço da caneta: cor ARGB, espessura e pontos (x, y) intercalados.
/// Na partitura a unidade é 1/40 da largura da página.
public struct InkStroke: Sendable, Equatable, Codable {
    public var color: Int64
    public var width: Double
    public var points: [Double]
    public var highlighter: Bool

    public init(color: Int64, width: Double, points: [Double], highlighter: Bool = false) {
        self.color = color; self.width = width; self.points = points; self.highlighter = highlighter
    }

    enum CodingKeys: String, CodingKey { case color, width, points, highlighter }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        color = try c.decode(Int64.self, forKey: .color)
        width = try c.decode(Double.self, forKey: .width)
        points = try c.decode([Double].self, forKey: .points)
        highlighter = try c.decodeIfPresent(Bool.self, forKey: .highlighter) ?? false
    }
}

/// Anotações à mão: a chave é a página (partitura, a partir de 0) ou o número de colunas (cifra).
public struct SongInk: Sendable, Equatable, Codable {
    public var layouts: [String: [InkStroke]] = [:]

    public init(layouts: [String: [InkStroke]] = [:]) { self.layouts = layouts }

    public var isEmpty: Bool { layouts.values.allSatisfy(\.isEmpty) }

    public func strokes(_ key: Int) -> [InkStroke] { layouts[String(key)] ?? [] }

    public func with(_ key: Int, _ strokes: [InkStroke]) -> SongInk {
        var copy = self
        if strokes.isEmpty { copy.layouts[String(key)] = nil } else { copy.layouts[String(key)] = strokes }
        return copy
    }

    enum CodingKeys: String, CodingKey { case layouts }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        layouts = try c.decodeIfPresent([String: [InkStroke]].self, forKey: .layouts) ?? [:]
    }
}
