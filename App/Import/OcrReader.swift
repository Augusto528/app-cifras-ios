import CifrasCore
import PDFKit
import UIKit
import Vision

/// Leitura de cifra por foto ou PDF (4.7): o Vision acha as palavras e o `OcrLayout` do CifrasCore
/// reconstrói o alinhamento entre acordes e letra.
enum OcrReader {
    static let maxPdfPages = 6

    /// Foto tirada com o aparelho em pé vem deitada, com a rotação só anotada: aqui os pixels ficam em pé.
    static func upright(_ image: UIImage) -> CGImage? {
        if image.imageOrientation == .up { return image.cgImage }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }.cgImage
    }

    static func text(from images: [CGImage]) throws -> String {
        try images.map { try OcrLayout.toText(words(in: $0)) }.joined(separator: "\n")
    }

    static func text(fromPDF url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let doc = PDFDocument(url: url) else { throw OcrError.unreadable }
        let images = (0..<min(doc.pageCount, maxPdfPages)).compactMap { i -> CGImage? in
            guard let page = doc.page(at: i) else { return nil }
            let box = page.bounds(for: .mediaBox)
            let scale = 2200 / max(box.width, 1)
            return page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .mediaBox).cgImage
        }
        return try text(from: images)
    }

    static func words(in image: CGImage) throws -> [OcrWord] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false // acordes não são palavras de dicionário
        request.recognitionLanguages = ["pt-BR", "en-US"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        let w = Double(image.width), h = Double(image.height)
        var out: [OcrWord] = []
        for observation in request.results ?? [] {
            guard let best = observation.topCandidates(1).first else { continue }
            let text = best.string
            var cursor = text.startIndex
            while let start = text[cursor...].firstIndex(where: { !$0.isWhitespace }) {
                let end = text[start...].firstIndex(where: { $0.isWhitespace }) ?? text.endIndex
                if let box = try? best.boundingBox(for: start..<end) {
                    let r = box.boundingBox // normalizado, origem embaixo à esquerda
                    out.append(OcrWord(text: String(text[start..<end]), left: Int(r.minX * w), top: Int((1 - r.maxY) * h),
                                       right: Int(r.maxX * w), bottom: Int((1 - r.minY) * h)))
                }
                cursor = end
            }
        }
        return out
    }

    enum OcrError: LocalizedError {
        case unreadable
        var errorDescription: String? { "Não consegui ler esse arquivo." }
    }
}
