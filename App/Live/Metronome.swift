import AVFoundation
import CifrasCore
import Observation
import SwiftUI

/// Metrônomo (5.14): intervalo 60/BPM, acento no 1º de cada 4 tempos, som sintetizado.
@Observable @MainActor
final class MetronomeEngine {
    static let shared = MetronomeEngine()

    private(set) var running = false
    /// Muda a cada tempo, para o ponto piscar.
    private(set) var beat = 0
    var bpm = 100

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var task: Task<Void, Never>?
    private static let rate = 44100.0
    private var buffers: [Int: (accent: AVAudioPCMBuffer, normal: AVAudioPCMBuffer)] = [:]

    /// Sons: 0 clique, 1 bip, 2 madeira (frequência do acento e do tempo comum).
    static let sounds: [(name: String, accent: Double, normal: Double)] = [
        ("Clique", 1800, 1200), ("Bip", 1000, 700), ("Madeira", 900, 600),
    ]

    init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
    }

    func start(bpm: Int, sound: Int) {
        stop()
        self.bpm = bpm
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        guard play() else { return }
        let pair = buffer(sound)
        running = true
        task = Task { [weak self] in
            // Cada tempo é marcado no relógio do áudio com 0,15 s de folga: o clique sai na hora certa
            // mesmo com a tela ocupada (rolando a cifra ou virando a página).
            let ahead = 0.15
            var next = ahead
            var n = 0
            while !Task.isCancelled, let self {
                // Ligação ou fone desconectado param o áudio do sistema: liga de novo, e a contagem recomeça.
                if !self.engine.isRunning || !self.player.isPlaying {
                    guard self.play() else { self.stop(); return }
                    next = ahead
                }
                next = max(next, self.now + 0.02)
                self.player.scheduleBuffer(Metronome.isAccent(beat: n) ? pair.accent : pair.normal,
                                           at: AVAudioTime(sampleTime: AVAudioFramePosition(next * Self.rate), atRate: Self.rate), options: [], completionHandler: nil)
                try? await Task.sleep(for: .seconds(max(next - self.now, 0)))
                if Task.isCancelled { return }
                self.beat = n
                n += 1
                next += Metronome.interval(bpm: self.bpm)
                try? await Task.sleep(for: .seconds(max(next - ahead - self.now, 0)))
            }
        }
    }

    /// Segundos desde que o tocador ligou, no relógio do áudio.
    private var now: Double {
        guard let t = player.lastRenderTime, t.isSampleTimeValid, let p = player.playerTime(forNodeTime: t) else { return 0 }
        return Double(p.sampleTime) / p.sampleRate
    }

    /// Liga o áudio. Sem o motor rodando, `player.play()` derruba o app.
    private func play() -> Bool {
        player.stop()
        if !engine.isRunning { try? engine.start() }
        guard engine.isRunning else { return false }
        player.play()
        return true
    }

    func stop() {
        task?.cancel()
        task = nil
        player.stop()
        running = false
    }

    private func buffer(_ sound: Int) -> (accent: AVAudioPCMBuffer, normal: AVAudioPCMBuffer) {
        let index = min(max(sound, 0), Self.sounds.count - 1)
        if let b = buffers[index] { return b }
        let s = Self.sounds[index]
        let pair = (accent: tone(s.accent), normal: tone(s.normal))
        buffers[index] = pair
        return pair
    }

    private func tone(_ frequency: Double) -> AVAudioPCMBuffer {
        let rate = 44100.0, frames = AVAudioFrameCount(rate * 0.05)
        let buf = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!, frameCapacity: frames)!
        buf.frameLength = frames
        let data = buf.floatChannelData![0]
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            data[i] = Float(sin(2 * .pi * frequency * t) * exp(-t * 70) * 0.8)
        }
        return buf
    }
}

/// Painel do metrônomo: BPM, marcar por toque, ligar e desligar. O BPM fica salvo na música.
struct MetronomePanel: View {
    let song: Song
    @Environment(LibraryModel.self) private var library
    @AppStorage(Prefs.metronomeSound) private var sound = 0
    @State private var tap = BpmTap()
    @State private var bpm = 100
    private var engine: MetronomeEngine { .shared }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Circle().fill(engine.running && engine.beat % 2 == 0 ? Palette.orange : Color.secondary.opacity(0.3)).frame(width: 14, height: 14)
                Text("\(bpm) BPM").font(.title2.bold().monospacedDigit())
            }
            Stepper("BPM", value: $bpm, in: Metronome.range).labelsHidden()
            Button("Marcar no toque", systemImage: "hand.tap") {
                if let v = tap.tap(at: ProcessInfo.processInfo.systemUptime) { bpm = v }
            }
            .buttonStyle(.bordered)
            Picker("Som", selection: $sound) {
                ForEach(MetronomeEngine.sounds.indices, id: \.self) { Text(MetronomeEngine.sounds[$0].name).tag($0) }
            }
            .pickerStyle(.segmented)
            Button(engine.running ? "Parar" : "Ligar", systemImage: engine.running ? "stop.fill" : "play.fill") {
                if engine.running { engine.stop() } else { engine.start(bpm: bpm, sound: sound) }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(width: 280)
        .onAppear { bpm = song.bpm ?? engine.bpm }
        .onChange(of: bpm) { _, v in
            // Só abrir o painel não conta: o valor mostrado é o da música ou o último usado.
            let shown = song.bpm ?? engine.bpm
            engine.bpm = v
            if v != shown { library.adjust(song.id) { $0.bpm = v } }
        }
        .onChange(of: sound) { _, v in if engine.running { engine.start(bpm: bpm, sound: v) } }
    }
}
