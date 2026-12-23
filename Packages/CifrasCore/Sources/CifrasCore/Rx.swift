import Foundation

/// Expressão regular com a mesma semântica do `Regex` do Kotlin usado no app Android
/// (`matchEntire`, `matches`, `containsMatchIn`). Grupos que não casaram voltam como "".
struct Rx: @unchecked Sendable {
    private let any: NSRegularExpression
    private let whole: NSRegularExpression

    init(_ pattern: String, ignoreCase: Bool = false) {
        let options: NSRegularExpression.Options = ignoreCase ? [.caseInsensitive] : []
        any = try! NSRegularExpression(pattern: pattern, options: options)
        whole = try! NSRegularExpression(pattern: "^(?:" + pattern + ")\\z", options: options)
    }

    /// O texto inteiro casa: devolve os grupos (0 = tudo), ou nulo.
    func matchEntire(_ text: String) -> [String]? {
        let ns = text as NSString
        guard let m = whole.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return Self.groups(m, ns)
    }

    func matches(_ text: String) -> Bool { matchEntire(text) != nil }

    /// Primeira ocorrência em qualquer ponto do texto.
    func find(_ text: String) -> [String]? {
        let ns = text as NSString
        guard let m = any.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return Self.groups(m, ns)
    }

    func containsMatch(in text: String) -> Bool { find(text) != nil }

    func findAll(_ text: String) -> [String] {
        let ns = text as NSString
        return any.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    /// `replace(text) { … }` do Kotlin: troca cada ocorrência pelo que `transform` devolver, na ordem.
    func replace(in text: String, _ transform: (String) -> String) -> String {
        let ns = text as NSString
        var out = "", end = 0
        for m in any.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: end, length: m.range.location - end)) + transform(ns.substring(with: m.range))
            end = m.range.location + m.range.length
        }
        return out + ns.substring(from: end)
    }

    func replaceAll(in text: String, with replacement: String) -> String {
        let ns = text as NSString
        return any.stringByReplacingMatches(
            in: text, range: NSRange(location: 0, length: ns.length),
            withTemplate: NSRegularExpression.escapedTemplate(for: replacement)
        )
    }

    private static func groups(_ m: NSTextCheckingResult, _ ns: NSString) -> [String] {
        (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }
}

// MARK: - Pequenas ajudas de texto (equivalentes às do Kotlin)

extension String {
    /// `isBlank` do Kotlin.
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
    var isNotBlank: Bool { !isBlank }

    /// `trim()` do Kotlin.
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// `trimEnd()` do Kotlin.
    var trimmedEnd: String {
        var chars = Array(self)
        while let last = chars.last, last.isWhitespace { chars.removeLast() }
        return String(chars)
    }

    /// `trim(vararg chars)` do Kotlin.
    func trimming(_ set: Set<Character>) -> String {
        var chars = Array(self)
        while let f = chars.first, set.contains(f) { chars.removeFirst() }
        while let l = chars.last, set.contains(l) { chars.removeLast() }
        return String(chars)
    }

    /// Partes separadas por espaços, sem vazias (`split(Regex("\\s+")).filter { it.isNotEmpty() }`).
    var words: [String] { split(whereSeparator: \.isWhitespace).map(String.init) }

    /// `split(char)` do Kotlin: mantém as partes vazias.
    func splitKeepingEmpty(_ separator: Character) -> [String] {
        split(separator: separator, omittingEmptySubsequences: false).map(String.init)
    }

    /// `lines()` do Kotlin: quebra em \r\n, \n ou \r.
    var kotlinLines: [String] {
        var out: [String] = []
        var current = ""
        var previousCR = false
        for scalar in unicodeScalars {
            if scalar == "\n" {
                if previousCR { previousCR = false; continue }
                out.append(current); current = ""
            } else if scalar == "\r" {
                out.append(current); current = ""; previousCR = true; continue
            } else {
                current.unicodeScalars.append(scalar)
            }
            previousCR = false
        }
        out.append(current)
        return out
    }

    func padEnd(_ length: Int) -> String {
        count >= length ? self : self + String(repeating: " ", count: length - count)
    }

    /// Primeira letra maiúscula (`replaceFirstChar { it.uppercase() }`).
    var firstUppercased: String {
        guard let f = first else { return self }
        return f.uppercased() + dropFirst()
    }
}

extension Character {
    var isAsciiDigit: Bool { isASCII && isNumber }
}

/// `Math.floorMod`.
@inline(__always) func floorMod(_ a: Int, _ n: Int) -> Int {
    let r = a % n
    return r < 0 ? r + n : r
}
