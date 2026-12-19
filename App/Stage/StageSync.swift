import CifrasCore
import Network
import Observation
import SwiftUI

enum SyncRole { case idle, leading, following }

/// Guarda o que sobrou de uma linha entre uma leitura e outra (as leituras chegam em fila, uma de cada vez).
final class LineBox: @unchecked Sendable { var value = StageLineBuffer() }

struct FoundLeader: Identifiable, Hashable {
    let name: String
    let endpoint: NWEndpoint
    var id: String { name }
}

/// Palco sincronizado pela rede Wi-Fi, sem internet: um aparelho conduz e publica o que mostra (música,
/// tom, rolagem, página); os outros acham o serviço Bonjour `_cifraspalco._tcp` e acompanham.
/// Uma linha de JSON por mensagem numa conexão TCP, como no app Android.
@Observable @MainActor
final class StageSync {
    static let shared = StageSync()

    private(set) var role = SyncRole.idle
    private(set) var followers = 0
    /// Endereço deste aparelho, para digitar no outro se ele não aparecer sozinho.
    private(set) var address: String?
    private(set) var leaders: [FoundLeader] = []
    private(set) var received: StageMessage?
    private(set) var status: String?

    private var listener: NWListener?
    private var clients: [NWConnection] = []
    private var last: StageMessage?
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var target: NWEndpoint?

    // MARK: Conduzir

    func startLeading() {
        stop()
        do {
            let l = try NWListener(using: .tcp)
            l.service = NWListener.Service(name: "Cifras · \(UIDevice.current.name)", type: StageAddress.serviceType)
            l.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated { self?.listenerChanged(state, l) }
            }
            l.newConnectionHandler = { [weak self] c in
                MainActor.assumeIsolated { self?.accept(c) }
            }
            listener = l
            role = .leading
            status = nil
            l.start(queue: .main)
        } catch {
            status = "Não foi possível abrir a conexão neste aparelho."
        }
    }

    private func listenerChanged(_ state: NWListener.State, _ l: NWListener) {
        guard listener === l else { return }
        switch state {
        case .ready:
            if let p = l.port?.rawValue { address = Self.localIPv4().map { "\($0):\(p)" } }
        case .failed:
            status = "Não foi possível abrir a conexão neste aparelho."
            stop()
        default: break
        }
    }

    private func accept(_ c: NWConnection) {
        c.stateUpdateHandler = { [weak self, weak c] state in
            MainActor.assumeIsolated {
                guard let self, let c else { return }
                switch state {
                case .failed, .cancelled: self.drop(c)
                default: break
                }
            }
        }
        c.start(queue: .main)
        clients.append(c)
        followers = clients.count
        if let last, let data = try? last.line() { c.send(content: data, completion: .contentProcessed { _ in }) }
        // Só para saber quando o outro lado saiu.
        c.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self, weak c] _, _, done, error in
            MainActor.assumeIsolated { if (done || error != nil), let c { self?.drop(c) } }
        }
    }

    private func drop(_ c: NWConnection) {
        c.cancel()
        clients.removeAll { $0 === c }
        followers = clients.count
    }

    /// Publica o que está na tela; só vale enquanto este aparelho conduz.
    func publish(_ message: StageMessage) {
        guard role == .leading, message != last else { return }
        last = message
        guard let data = try? message.line() else { return }
        for c in clients { c.send(content: data, completion: .contentProcessed { _ in }) }
    }

    // MARK: Seguir

    func startDiscovery() {
        guard browser == nil else { return }
        leaders = []
        let b = NWBrowser(for: .bonjour(type: StageAddress.serviceType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap { r -> FoundLeader? in
                if case .service(let name, _, _, _) = r.endpoint { FoundLeader(name: name, endpoint: r.endpoint) } else { nil }
            }
            MainActor.assumeIsolated { self?.leaders = found.sorted { $0.name < $1.name } }
        }
        b.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                MainActor.assumeIsolated { self?.status = "Não foi possível procurar na rede. Confira se o Wi-Fi está ligado." }
            }
        }
        browser = b
        b.start(queue: .main)
    }

    func stopDiscovery() {
        browser?.cancel()
        browser = nil
    }

    func follow(_ leader: FoundLeader) { follow(endpoint: leader.endpoint) }

    /// Segue pelo endereço mostrado no aparelho que conduz ("192.168.0.12:41234").
    @discardableResult
    func follow(address text: String) -> Bool {
        guard let a = StageAddress.parse(text), let port = NWEndpoint.Port(rawValue: UInt16(a.port)) else { return false }
        follow(endpoint: .hostPort(host: NWEndpoint.Host(a.host), port: port))
        return true
    }

    private func follow(endpoint: NWEndpoint) {
        stopLeading()
        connection?.cancel()
        received = nil
        role = .following
        target = endpoint
        status = "Conectando…"
        connect()
    }

    private func connect() {
        guard let endpoint = target, role == .following else { return }
        let c = NWConnection(to: endpoint, using: .tcp)
        connection = c
        let buffer = LineBox()
        c.stateUpdateHandler = { [weak self, weak c] state in
            MainActor.assumeIsolated {
                guard let self, let c, self.connection === c else { return }
                switch state {
                case .ready: self.status = nil
                case .failed, .waiting: self.lost(c, "Sem conexão com o aparelho que conduz. Tentando de novo…")
                default: break
                }
            }
        }
        c.start(queue: .main)
        func read() {
            c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self, weak c] data, _, done, error in
                MainActor.assumeIsolated {
                    guard let self, let c, self.connection === c else { return }
                    if let data {
                        for line in buffer.value.append(data) {
                            if let m = StageMessage.decode(line: line) { self.received = m }
                        }
                    }
                    if done || error != nil { self.lost(c, "A conexão caiu. Tentando de novo…") } else { read() }
                }
            }
        }
        read()
    }

    private func lost(_ c: NWConnection, _ text: String) {
        c.cancel()
        guard role == .following, connection === c else { return }
        status = text
        connection = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if self?.role == .following, self?.connection == nil { self?.connect() }
        }
    }

    // MARK: Parar

    private func stopLeading() {
        listener?.cancel()
        listener = nil
        for c in clients { c.cancel() }
        clients = []
        followers = 0
        address = nil
        last = nil
    }

    func stop() {
        stopLeading()
        connection?.cancel()
        connection = nil
        target = nil
        received = nil
        status = nil
        role = .idle
    }

    /// Endereço IPv4 do Wi-Fi.
    static func localIPv4() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var found: String?
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let addr = p.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  String(cString: p.pointee.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                found = String(cString: host)
            }
        }
        return found
    }
}
