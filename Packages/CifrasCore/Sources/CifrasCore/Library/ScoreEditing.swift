import Foundation

/// Regras das partituras PDF, iguais às do Android.
extension LibraryData {
    public func score(_ id: String) -> Score? { scores.first { $0.id == id } }

    public mutating func updateScore(_ id: String, _ change: (inout Score) -> Void) {
        if let i = scores.firstIndex(where: { $0.id == id }) { change(&scores[i]) }
    }

    /// Apaga as partituras; saem dos repertórios e deixam de estar ligadas a cifras.
    public mutating func deleteScores(_ ids: Set<String>) {
        scores.removeAll { ids.contains($0.id) }
        for i in songs.indices where songs[i].scoreId.map(ids.contains) == true { songs[i].scoreId = nil }
        for i in setlists.indices {
            setlists[i].items.removeAll { if case .score(let id) = $0.kind { ids.contains(id) } else { false } }
        }
    }

    public mutating func addScores(_ ids: Set<String>, toFolder folderId: String) {
        for i in scores.indices where ids.contains(scores[i].id) && !scores[i].folderIds.contains(folderId) {
            scores[i].folderIds.append(folderId)
        }
    }

    public mutating func removeScores(_ ids: Set<String>, fromFolder folderId: String) {
        for i in scores.indices where ids.contains(scores[i].id) { scores[i].folderIds.removeAll { $0 == folderId } }
    }

    public mutating func setScoreGroup(_ ids: Set<String>, groupId: String?) {
        for i in scores.indices where ids.contains(scores[i].id) { scores[i].groupId = groupId }
    }

    /// Liga (ou desliga, com nulo) uma cifra a uma partitura.
    public mutating func link(song songId: String, toScore scoreId: String?) {
        if let i = songs.firstIndex(where: { $0.id == songId }) { songs[i].scoreId = scoreId }
    }

    /// Cifras ligadas a esta partitura.
    public func songs(linkedTo scoreId: String) -> [Song] { songs.filter { $0.scoreId == scoreId } }
}

extension Score {
    /// Conta como "tocada" no máximo uma vez a cada 30 minutos, como nas cifras.
    public mutating func markPlayed(at now: Int64) {
        lastOpenedAt = now
        if lastPlayedAt.map({ now - $0 >= 30 * 60_000 }) ?? true {
            playCount += 1
            lastPlayedAt = now
        }
    }

    /// Página aberta de novo: sempre dentro do PDF.
    public var resumePage: Int { min(max(lastPage ?? 0, 0), max(pageCount - 1, 0)) }
}

/// Como o leitor de partitura arruma as páginas e recorta as margens.
public enum ScoreLayout {
    /// Duas páginas lado a lado quando a área é bem mais larga que alta e o PDF tem mais de uma página.
    public static func pagesPerScreen(width: Double, height: Double, pageCount: Int) -> Int {
        width > height * 1.1 && pageCount > 1 ? 2 : 1
    }

    /// Primeira página de cada tela ao ler (2 por tela: 0, 2, 4…).
    public static func spreadStart(page: Int, perScreen: Int) -> Int { perScreen == 2 ? page - page % 2 : page }

    /// Margem em branco: acha o retângulo com conteúdo (luminância < 225) mais uma folga de 1,5%.
    /// `luma` tem `width × height` valores de 0 a 255. Devolve frações (esq, cima, dir, baixo) ou nulo
    /// se a página é toda branca.
    public static func cropRect(luma: [UInt8], width: Int, height: Int) -> (left: Double, top: Double, right: Double, bottom: Double)? {
        guard width > 0, height > 0, luma.count >= width * height else { return nil }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where luma[y * width + x] < 225 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= 0 else { return nil }
        let pad = 0.015
        let w = Double(width), h = Double(height)
        return (max(0, Double(minX) / w - pad), max(0, Double(minY) / h - pad),
                min(1, Double(maxX + 1) / w + pad), min(1, Double(maxY + 1) / h + pad))
    }

    /// Largura máxima ao renderizar uma página.
    public static let maxRenderWidth = 2400

    /// Próxima página ao virar, em páginas inteiras (de `perScreen` em `perScreen`).
    public static func turn(page: Int, forward: Bool, perScreen: Int, pageCount: Int) -> Int {
        let start = spreadStart(page: page, perScreen: perScreen)
        let next = forward ? start + perScreen : start - perScreen
        return min(max(next, 0), max(pageCount - 1, 0))
    }
}

/// Título do arquivo (sem ".pdf") para uma partitura recém-importada.
public func scoreTitle(fromFileName name: String) -> String {
    let base = name.lowercased().hasSuffix(".pdf") ? String(name.dropLast(4)) : name
    let t = base.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
    return t.isEmpty ? "Partitura" : t
}
