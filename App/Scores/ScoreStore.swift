import CifrasCore
import PDFKit
import SwiftUI

extension LibraryModel {
    func pdfURL(_ scoreId: String) -> URL { files.pdfURL(scoreId) }

    /// Copia o PDF para `scores/<id>.pdf` e cria a partitura. Devolve a partitura criada.
    @discardableResult
    func importScore(from url: URL) throws -> Score {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let doc = PDFDocument(url: url), doc.pageCount > 0 else {
            throw LibraryError(message: "\(url.lastPathComponent) não é um PDF válido.")
        }
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: files.scoresDir, withIntermediateDirectories: true)
        let target = files.pdfURL(id)
        try FileManager.default.copyItem(at: url, to: target)
        let now = Self.nowMs
        var score = Score(id: id, title: scoreTitle(fromFileName: url.lastPathComponent), fileName: "\(id).pdf",
                          pageCount: doc.pageCount, createdAt: now, updatedAt: now)
        score.lastPage = 0
        do { try update { $0.scores.append(score) } } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
        return score
    }

    /// Apaga as partituras e os PDFs.
    func deleteScores(_ ids: Set<String>) throws {
        try update { $0.deleteScores(ids) }
        for id in ids { try? FileManager.default.removeItem(at: files.pdfURL(id)) }
        ScoreImages.forget(ids)
    }

    func adjustScore(_ id: String, _ change: (inout Score) -> Void) {
        try? update { $0.updateScore(id, change) }
    }
}

/// Uma página pronta para mostrar: imagem (já recortada, se pedido) e onde ela fica na página inteira.
struct ScorePage: @unchecked Sendable {
    var image: UIImage
    /// Parte da página inteira que a imagem mostra (frações: esquerda, cima, direita, baixo).
    var crop: (left: Double, top: Double, right: Double, bottom: Double)
    /// Altura / largura da página inteira.
    var aspect: Double
}

/// Renderiza páginas do PDF (e miniaturas) fora da tela principal, com cache.
enum ScoreImages {
    private final class Box { let page: ScorePage; init(_ p: ScorePage) { page = p } }
    nonisolated(unsafe) private static let cache = { let c = NSCache<NSString, Box>(); c.countLimit = 8; return c }() // ~30 MB por página
    nonisolated(unsafe) private static let thumbs = NSCache<NSString, UIImage>()
    nonisolated(unsafe) private static var cropRects: [String: (Double, Double, Double, Double)?] = [:]
    private static let lock = NSLock()

    static func forget(_ ids: Set<String>) {
        cache.removeAllObjects(); thumbs.removeAllObjects()
        lock.withLock { for k in cropRects.keys where ids.contains(where: { k.hasPrefix($0) }) { cropRects[k] = nil } }
    }

    static func thumbnail(_ url: URL, id: String) async -> UIImage? {
        if let hit = thumbs.object(forKey: id as NSString) { return hit }
        let image = await Task.detached(priority: .utility) { () -> UIBox in
            guard let page = PDFDocument(url: url)?.page(at: 0) else { return UIBox(nil) }
            return UIBox(page.thumbnail(of: CGSize(width: 480, height: 480 * page.bounds(for: .cropBox).height / max(page.bounds(for: .cropBox).width, 1)), for: .cropBox))
        }.value.image
        if let image { thumbs.setObject(image, forKey: id as NSString) }
        return image
    }

    private struct UIBox: @unchecked Sendable { let image: UIImage?; init(_ i: UIImage?) { image = i } }
    private struct PageBox: @unchecked Sendable { let page: ScorePage?; init(_ p: ScorePage?) { page = p } }

    /// `width` em pixels da página inteira (no máximo 2400).
    static func page(_ url: URL, id: String, index: Int, width: Int, crop: Bool) async -> ScorePage? {
        let w = min(max(width, 300), ScoreLayout.maxRenderWidth)
        let key = "\(id)|\(index)|\(w)|\(crop)" as NSString
        if let hit = cache.object(forKey: key) { return hit.page }
        let cached = lock.withLock { cropRects["\(id)|\(index)"] }
        let result = await Task.detached(priority: .userInitiated) { () -> PageBox in
            guard let doc = PDFDocument(url: url), let page = doc.page(at: index) else { return PageBox(nil) }
            let box = page.bounds(for: .cropBox)
            guard box.width > 0, box.height > 0 else { return PageBox(nil) }
            let aspect = Double(box.height / box.width)
            let size = CGSize(width: CGFloat(w), height: CGFloat(w) * box.height / box.width)
            let full = page.thumbnail(of: size, for: .cropBox)
            var rect: (Double, Double, Double, Double) = (0, 0, 1, 1)
            if crop {
                if let known = cached { rect = known ?? rect } else {
                    let found = findCrop(page)
                    lock.withLock { cropRects["\(id)|\(index)"] = .some(found) }
                    rect = found ?? rect
                }
            }
            guard crop, rect != (0, 0, 1, 1), let cg = full.cgImage else {
                return PageBox(ScorePage(image: full, crop: (0, 0, 1, 1), aspect: aspect))
            }
            let pw = Double(cg.width), ph = Double(cg.height)
            let area = CGRect(x: rect.0 * pw, y: rect.1 * ph, width: (rect.2 - rect.0) * pw, height: (rect.3 - rect.1) * ph).integral
            guard let part = cg.cropping(to: area) else { return PageBox(ScorePage(image: full, crop: (0, 0, 1, 1), aspect: aspect)) }
            return PageBox(ScorePage(image: UIImage(cgImage: part, scale: full.scale, orientation: .up), crop: rect, aspect: aspect))
        }.value.page
        if let result { cache.setObject(Box(result), forKey: key) }
        return result
    }

    /// Mede as margens brancas numa versão pequena da página (300 px de largura).
    private static func findCrop(_ page: PDFPage) -> (Double, Double, Double, Double)? {
        let box = page.bounds(for: .cropBox)
        let w = 300, h = max(Int(300 * box.height / box.width), 1)
        let image = page.thumbnail(of: CGSize(width: w, height: h), for: .cropBox)
        guard let cg = image.cgImage else { return nil }
        let pw = cg.width, ph = cg.height
        var luma = [UInt8](repeating: 255, count: pw * ph)
        let drawn = luma.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: pw, height: ph))
            return true
        }
        guard drawn, let r = ScoreLayout.cropRect(luma: luma, width: pw, height: ph) else { return nil }
        return (r.left, r.top, r.right, r.bottom)
    }
}
