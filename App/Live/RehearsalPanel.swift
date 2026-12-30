import AVFoundation
import CifrasCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Toca o MP3 de ensaio (com trecho A–B e velocidade) e grava memos.
@Observable @MainActor
final class RehearsalPlayer: NSObject, AVAudioPlayerDelegate {
    private(set) var playing = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var recording = false
    private(set) var playingMemo: URL?
    var loopA: Double?
    var loopB: Double?
    var speed: Float = 1 { didSet { player?.rate = speed } }

    private var player: AVAudioPlayer?
    private var memoPlayer: AVAudioPlayer?
    private var recorder: AVAudioRecorder?
    private var ticker: Task<Void, Never>?

    func load(_ url: URL?) {
        stop()
        guard let url, let p = try? AVAudioPlayer(contentsOf: url) else { player = nil; duration = 0; position = 0; return }
        p.enableRate = true
        p.rate = speed
        p.prepareToPlay()
        player = p
        duration = p.duration
        position = 0
        loopA = nil; loopB = nil
    }

    func togglePlay() {
        guard let player else { return }
        if playing { player.pause(); playing = false; ticker?.cancel(); return }
        useAudio()
        player.rate = speed
        player.play()
        playing = true
        ticker = Task { [weak self] in
            while !Task.isCancelled, let self {
                self.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func tick() {
        guard let player else { return }
        if let a = loopA, let b = loopB, b > a, player.currentTime >= b { player.currentTime = a }
        position = player.currentTime
        guard !player.isPlaying && playing else { return }
        // Com o B no fim da faixa, o áudio acaba antes de o trecho voltar.
        if let a = loopA, loopB != nil { player.currentTime = a; player.play() } else { playing = false; ticker?.cancel() }
    }

    /// Só tocar: som normal, inclusive em fone Bluetooth. Gravando: microfone e som juntos.
    private func useAudio(record: Bool = false) {
        let session = AVAudioSession.sharedInstance()
        if record || recording { try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]) }
        else { try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers]) }
        try? session.setActive(true)
    }

    func seek(_ t: Double) { player?.currentTime = t; position = t }

    func stop() {
        ticker?.cancel()
        player?.stop(); memoPlayer?.stop()
        playing = false; playingMemo = nil
        // Fechar o painel gravando também termina o arquivo.
        if recording { recorder?.stop(); recording = false }
    }

    // MARK: Memos

    func toggleRecording(into dir: URL) async -> Bool {
        if recording { recorder?.stop(); recording = false; return true }
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        useAudio(record: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"
        let url = dir.appendingPathComponent("memo-\(f.string(from: Date())).m4a")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1,
                                       AVEncoderBitRateKey: 96000]
        recorder = try? AVAudioRecorder(url: url, settings: settings)
        recording = recorder?.record() ?? false
        return recording
    }

    func playMemo(_ url: URL) {
        memoPlayer?.stop()
        if playingMemo == url { playingMemo = nil; return }
        useAudio()
        memoPlayer = try? AVAudioPlayer(contentsOf: url)
        memoPlayer?.delegate = self
        memoPlayer?.play()
        playingMemo = url
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.playingMemo = nil }
    }
}

/// Painel de ensaio (4.4): MP3, trecho A–B, velocidade 50/75/100% e gravações.
struct RehearsalPanel: View {
    let song: Song
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var player = RehearsalPlayer()
    @State private var picking = false
    @State private var memos: [URL] = []
    @State private var error: String?

    private var audioURL: URL? {
        song.audioFile.map { library.files.audioDir.appendingPathComponent($0) }
            .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("MP3 de ensaio") {
                    if audioURL != nil {
                        HStack {
                            Button(player.playing ? "Pausar" : "Tocar", systemImage: player.playing ? "pause.fill" : "play.fill") { player.togglePlay() }
                                .buttonStyle(.borderedProminent)
                            Text("\(time(player.position)) / \(time(player.duration))").monospacedDigit()
                        }
                        Slider(value: Binding(get: { player.position }, set: { player.seek($0) }), in: 0...max(player.duration, 1))
                        HStack {
                            Button("A: \(player.loopA.map(time) ?? "—")") { player.loopA = player.position }
                            Button("B: \(player.loopB.map(time) ?? "—")") { player.loopB = player.position }
                            Button("Limpar") { player.loopA = nil; player.loopB = nil }
                        }
                        .buttonStyle(.bordered)
                        Picker("Velocidade", selection: Binding(get: { player.speed }, set: { player.speed = $0 })) {
                            Text("50%").tag(Float(0.5)); Text("75%").tag(Float(0.75)); Text("100%").tag(Float(1))
                        }
                        .pickerStyle(.segmented)
                    }
                    Button(audioURL == nil ? "Escolher MP3" : "Trocar MP3", systemImage: "music.note") { picking = true }
                }
                Section("Gravações de ensaio") {
                    Button(player.recording ? "Parar a gravação" : "Gravar", systemImage: player.recording ? "stop.circle.fill" : "mic.circle") {
                        Task {
                            let ok = await player.toggleRecording(into: library.files.memosDir(song.id))
                            if !ok { error = "Não consegui gravar. Confira em Ajustes se a Cifras pode usar o microfone." }
                            memos = library.files.memos(song.id)
                        }
                    }
                    .foregroundStyle(player.recording ? .red : Palette.orange)
                    ForEach(memos, id: \.self) { url in
                        HStack {
                            Button { player.playMemo(url) } label: {
                                Image(systemName: player.playingMemo == url ? "stop.fill" : "play.fill")
                            }
                            .buttonStyle(.plain)
                            Text(label(url))
                            Spacer()
                        }
                    }
                    .onDelete { offsets in
                        for i in offsets { try? FileManager.default.removeItem(at: memos[i]) }
                        memos = library.files.memos(song.id)
                    }
                }
            }
            .navigationTitle("Ensaio")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto") { player.stop(); dismiss() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.audio]) { result in
                do { try copyAudio(result.get()) } catch { self.error = error.localizedDescription }
            }
            .alert("Ensaio", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
            .onAppear { player.load(audioURL); memos = library.files.memos(song.id) }
            .onDisappear { player.stop() }
        }
    }

    private func copyAudio(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try FileManager.default.createDirectory(at: library.files.audioDir, withIntermediateDirectories: true)
        let name = "\(song.id).\(url.pathExtension.isEmpty ? "mp3" : url.pathExtension)"
        let dest = library.files.audioDir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: url, to: dest)
        library.adjust(song.id) { $0.audioFile = name }
        player.load(dest)
    }

    private func time(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    private func label(_ url: URL) -> String {
        url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "memo-", with: "Gravação ")
    }
}
