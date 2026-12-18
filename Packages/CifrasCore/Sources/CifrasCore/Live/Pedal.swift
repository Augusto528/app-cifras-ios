import Foundation

/// O que um botão do pedal faz (5.13).
public enum PedalAction: String, Sendable, CaseIterable {
    case nextPage = "NEXT_PAGE", prevPage = "PREV_PAGE", nextSong = "NEXT_SONG", prevSong = "PREV_SONG"
    case toggleScroll = "TOGGLE_SCROLL", toggleLinked = "TOGGLE_LINKED", none = "NONE"

    public var label: String {
        switch self {
        case .nextPage: "Próxima página"
        case .prevPage: "Página anterior"
        case .nextSong: "Próxima música"
        case .prevSong: "Música anterior"
        case .toggleScroll: "Ligar/desligar a rolagem"
        case .toggleLinked: "Alternar cifra e partitura"
        case .none: "Nada"
        }
    }
}

/// Ajustes do pedal. Pedais Bluetooth se apresentam como teclado; cada tecla é guardada pelo código
/// Unicode do caractere que ela gera (setas e Page Up/Down usam os códigos de tecla de função da Apple).
public struct PedalConfig: Sendable, Equatable {
    public var keys: [Int: PedalAction]
    /// Segurar o botão de página troca de música.
    public var holdChangesSong = false
    /// Quanto da tela a cifra anda a cada página, em porcentagem.
    public var turnPercent = 85
    /// Nas partituras, virar meia página por vez.
    public var scoreHalfTurn = false
    /// Ignora toques repetidos mais rápidos que isto.
    public var debounceMs = 300

    public static let pageDown = 0xF72D, pageUp = 0xF72C
    public static let up = 0xF700, down = 0xF701, left = 0xF702, right = 0xF703
    public static let space = 0x20, enter = 0x0D

    public static let defaultKeys: [Int: PedalAction] = [
        pageDown: .nextPage, down: .nextPage, right: .nextPage, space: .nextPage,
        pageUp: .prevPage, up: .prevPage, left: .prevPage,
    ]

    public init(keys: [Int: PedalAction] = PedalConfig.defaultKeys) { self.keys = keys }

    public func action(for key: Int) -> PedalAction? { keys[key] }

    /// "código=AÇÃO;…", ordenado para ficar estável.
    public func encodeKeys() -> String {
        keys.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.rawValue)" }.joined(separator: ";")
    }

    public static func decodeKeys(_ text: String?) -> [Int: PedalAction] {
        guard let text, !text.isEmpty else { return defaultKeys }
        var out: [Int: PedalAction] = [:]
        for part in text.split(separator: ";") {
            let pieces = part.split(separator: "=")
            if pieces.count == 2, let code = Int(pieces[0]), let action = PedalAction(rawValue: String(pieces[1])) { out[code] = action }
        }
        return out
    }

    /// Nome para mostrar na lista de botões.
    public static func name(of key: Int) -> String {
        switch key {
        case pageDown: "Page Down"
        case pageUp: "Page Up"
        case up: "Seta para cima"
        case down: "Seta para baixo"
        case left: "Seta para a esquerda"
        case right: "Seta para a direita"
        case space: "Espaço"
        case enter: "Enter"
        default: Unicode.Scalar(UInt32(key)).map { "Tecla \"\($0)\"" } ?? "Tecla \(key)"
        }
    }
}

/// Decide o que cada evento de tecla faz (porta de `PedalKeys.kt`): proteção contra toque duplo e,
/// com "segurar troca de música", toque curto vira a página e segurar passa de música.
public struct PedalDecider: Sendable {
    public enum Phase: Sendable { case down, repeatDown, up }
    public struct Result: Sendable, Equatable {
        /// A tecla está configurada: o evento é consumido.
        public var handled: Bool
        public var action: PedalAction?
    }

    public static let holdSeconds = 0.6

    public var config: PedalConfig
    private var downAt: [Int: Double] = [:]
    private var last = -Double.infinity

    public init(config: PedalConfig = PedalConfig()) { self.config = config }

    public mutating func handle(key: Int, phase: Phase, now: Double) -> Result {
        guard let action = config.action(for: key) else { return Result(handled: false, action: nil) }
        let isPage = action == .nextPage || action == .prevPage
        if config.holdChangesSong && isPage {
            switch phase {
            case .down: downAt[key] = now
            case .repeatDown: break
            case .up:
                if let start = downAt.removeValue(forKey: key) {
                    let held = now - start >= Self.holdSeconds
                    return Result(handled: true, action: fire(held ? (action == .nextPage ? .nextSong : .prevSong) : action, now))
                }
            }
        } else if phase == .down {
            return Result(handled: true, action: fire(action, now))
        }
        return Result(handled: true, action: nil)
    }

    private mutating func fire(_ action: PedalAction, _ now: Double) -> PedalAction? {
        if action == .none || (now - last) * 1000 < Double(config.debounceMs) { return nil }
        last = now
        return action
    }
}

/// BPM por toque (5.14): até 8 toques; recomeça se passar 2,5 s sem tocar; resultado entre 20 e 300.
public struct BpmTap: Sendable {
    public static let maxTaps = 8, resetSeconds = 2.5
    private var taps: [Double] = []

    public init() {}

    /// Registra um toque e devolve o BPM estimado (precisa de pelo menos 2 toques).
    public mutating func tap(at now: Double) -> Int? {
        if let last = taps.last, now - last > Self.resetSeconds { taps = [] }
        taps.append(now)
        if taps.count > Self.maxTaps { taps.removeFirst() }
        guard taps.count >= 2 else { return nil }
        let average = (taps.last! - taps.first!) / Double(taps.count - 1)
        guard average > 0 else { return nil }
        return min(max(Int((60 / average).rounded()), 20), 300)
    }

    public mutating func reset() { taps = [] }
}

public enum Metronome {
    public static let range = 20...300
    /// Intervalo entre os tempos, em segundos.
    public static func interval(bpm: Int) -> Double { 60 / Double(min(max(bpm, range.lowerBound), range.upperBound)) }
    /// O 1º de cada 4 tempos tem acento.
    public static func isAccent(beat: Int) -> Bool { beat % 4 == 0 }
}
