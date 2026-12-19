import CifrasCore
import SwiftUI

/// Pedal Bluetooth e teclado (5.13): cada tecla faz a ação escolhida em Configurações → Pedal.
struct PedalKeysModifier: ViewModifier {
    @AppStorage(Prefs.pedalKeys) private var keysText = ""
    @AppStorage(Prefs.pedalHold) private var hold = false
    @AppStorage(Prefs.pedalDebounce) private var debounce = 300
    @State private var decider = PedalDecider()
    @FocusState private var focused: Bool
    let onAction: (PedalAction) -> Void

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onAppear { focused = true }
            .onKeyPress(phases: [.down, .repeat, .up]) { press in
                guard let code = press.key.character.unicodeScalars.first.map({ Int($0.value) }) else { return .ignored }
                var config = PedalConfig(keys: PedalConfig.decodeKeys(keysText))
                config.holdChangesSong = hold
                config.debounceMs = debounce
                decider.config = config
                let phase: PedalDecider.Phase = press.phase == .up ? .up : press.phase == .repeat ? .repeatDown : .down
                let result = decider.handle(key: code, phase: phase, now: ProcessInfo.processInfo.systemUptime)
                if let action = result.action { onAction(action) }
                return result.handled ? .handled : .ignored
            }
    }
}

extension View {
    func pedalKeys(_ onAction: @escaping (PedalAction) -> Void) -> some View { modifier(PedalKeysModifier(onAction: onAction)) }
}

/// Configurações do pedal (4.10): botões e ações, ensinar botão, testar, toque duplo e tamanho da página.
struct PedalSection: View {
    @AppStorage(Prefs.pedalKeys) private var keysText = ""
    @AppStorage(Prefs.pedalHold) private var hold = false
    @AppStorage(Prefs.pedalTurn) private var turn = 85
    @AppStorage(Prefs.pedalDebounce) private var debounce = 300
    @AppStorage(Prefs.pedalHalfTurn) private var halfTurn = false
    @State private var learning = false
    @State private var testing = false

    private var keys: [Int: PedalAction] { PedalConfig.decodeKeys(keysText) }

    var body: some View {
        Section {
            ForEach(keys.keys.sorted(), id: \.self) { code in
                Picker(PedalConfig.name(of: code), selection: Binding(
                    get: { keys[code] ?? .none },
                    set: { set(code, $0) }
                )) {
                    ForEach(PedalAction.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            Button("Ensinar botão", systemImage: "hand.tap") { learning = true }
            Button("Testar o pedal", systemImage: "checkmark.circle") { testing = true }
            Picker("Proteção contra toque duplo", selection: $debounce) {
                Text("Desligada").tag(0); Text("300 ms").tag(300); Text("600 ms").tag(600)
            }
            Picker("Quanto a cifra anda a cada página", selection: $turn) {
                ForEach([50, 75, 85, 100], id: \.self) { Text("\($0)%").tag($0) }
            }
            Toggle("Segurar o botão troca de música", isOn: $hold)
            Toggle("Meia página na partitura", isOn: $halfTurn)
            Button("Voltar aos botões padrão", role: .destructive) { keysText = "" }
        } header: {
            Text("Pedal e laterais da tela")
        } footer: {
            Text("Pedais Bluetooth se apresentam como teclado. Na cifra, tocar nos 20% das laterais do modo palco também vira a página.")
        }
        .sheet(isPresented: $learning) { LearnKeySheet { code, action in set(code, action) } }
        .sheet(isPresented: $testing) { TestKeySheet() }
    }

    private func set(_ code: Int, _ action: PedalAction) {
        var map = keys
        map[code] = action
        keysText = PedalConfig(keys: map).encodeKeys()
    }
}

/// Espera o próximo botão apertado e liga a uma ação.
struct LearnKeySheet: View {
    var onLearn: (Int, PedalAction) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var code: Int?
    @State private var action = PedalAction.nextPage
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(code.map { "Botão: \(PedalConfig.name(of: $0))" } ?? "Aperte agora o botão do pedal…")
                        .font(.headline)
                }
                Picker("O que ele faz", selection: $action) {
                    ForEach(PedalAction.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            .navigationTitle("Ensinar botão")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { if let code { onLearn(code, action) }; dismiss() }.disabled(code == nil)
                }
            }
            .focusable().focused($focused).focusEffectDisabled()
            .onAppear { focused = true }
            .onKeyPress(phases: .down) { press in
                code = press.key.character.unicodeScalars.first.map { Int($0.value) }
                return .handled
            }
        }
        .presentationDetents([.medium])
    }
}

/// Mostra qual botão chegou e o que ele faria.
struct TestKeySheet: View {
    @AppStorage(Prefs.pedalKeys) private var keysText = ""
    @Environment(\.dismiss) private var dismiss
    @State private var last: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Image(systemName: "keyboard").font(.system(size: 48)).foregroundStyle(Palette.orange)
                Text(last ?? "Aperte um botão do pedal").font(.title3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Testar o pedal")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto") { dismiss() } } }
            .focusable().focused($focused).focusEffectDisabled()
            .onAppear { focused = true }
            .onKeyPress(phases: .down) { press in
                guard let code = press.key.character.unicodeScalars.first.map({ Int($0.value) }) else { return .ignored }
                let action = PedalConfig.decodeKeys(keysText)[code]?.label ?? "sem ação"
                last = "\(PedalConfig.name(of: code)) → \(action)"
                return .handled
            }
        }
        .presentationDetents([.medium])
    }
}
