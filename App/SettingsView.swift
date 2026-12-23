import CifrasCore
import SwiftUI
import UniformTypeIdentifiers

/// Configurações (4.10): cifra e fonte, acordes, rolagem e backup.
/// Pedal, backup automático e cores personalizadas entram em etapas seguintes.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.theme) private var theme = "system"
    @AppStorage(Prefs.fontSize) private var fontSize = 18.0
    @AppStorage(Prefs.columns) private var columns = 1
    @AppStorage(Prefs.accidental) private var accidental = AccidentalPreference.auto.rawValue
    @AppStorage(Prefs.degrees) private var degrees = false
    @AppStorage(Prefs.scrollLevel) private var scrollLevel = 8.0
    @AppStorage(Prefs.instrument) private var instrument = "guitar"
    @AppStorage(Prefs.chordStrip) private var chordStrip = false
    @AppStorage(Prefs.metronomeSound) private var metronomeSound = 0
    @AppStorage(Prefs.fontStyle) private var fontStyle = "mono"
    @AppStorage(Prefs.chordStyle) private var chordStyle = "color"
    @AppStorage(Prefs.libraryPreview) private var libraryPreview = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Cifra e fonte") {
                    Picker("Tema", selection: $theme) {
                        Text("Sistema").tag("system"); Text("Claro").tag("light"); Text("Escuro").tag("dark")
                    }
                    Stepper("Tamanho da fonte: \(Int(fontSize))", value: $fontSize, in: 12...40, step: 2)
                    Picker("Colunas da cifra", selection: $columns) {
                        ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
                    }
                    Picker("Fonte da cifra", selection: $fontStyle) {
                        Text("Monoespaçada").tag("mono"); Text("Proporcional").tag("prop")
                    }
                    Toggle("Prévia na biblioteca", isOn: $libraryPreview)
                }
                Section("Rolagem e palco") {
                    Stepper("Velocidade padrão: \(Int(scrollLevel))", value: $scrollLevel, in: 1...20)
                    Picker("Som do metrônomo", selection: $metronomeSound) {
                        ForEach(MetronomeEngine.sounds.indices, id: \.self) { Text(MetronomeEngine.sounds[$0].name).tag($0) }
                    }
                }
                PedalSection()
                Section("Acordes") {
                    Picker("Sustenidos ou bemóis na transposição", selection: $accidental) {
                        Text("Automático").tag(AccidentalPreference.auto.rawValue)
                        Text("Sustenidos").tag(AccidentalPreference.sharps.rawValue)
                        Text("Bemóis").tag(AccidentalPreference.flats.rawValue)
                    }
                    Toggle("Graus no lugar dos acordes", isOn: $degrees)
                    Picker("Instrumento dos diagramas", selection: $instrument) {
                        Text("Violão").tag("guitar"); Text("Teclado").tag("keyboard")
                    }
                    Toggle("Faixa de acordes no topo da cifra", isOn: $chordStrip)
                    ColorPrefRow(title: "Cor dos acordes", key: Prefs.chordColor)
                    Picker("Estilo dos acordes", selection: $chordStyle) {
                        Text("Só colorido").tag("color"); Text("Com fundo marcado").tag("badge")
                    }
                }
                Section("Cores do app") {
                    ColorPrefRow(title: "Cifras", key: Prefs.colorSongs)
                    ColorPrefRow(title: "Partituras", key: Prefs.colorScores)
                    ColorPrefRow(title: "Repertórios", key: Prefs.colorSetlists)
                    ColorPrefRow(title: "Tocadas no calendário", key: Prefs.colorEvents, fallback: Palette.event)
                    ColorPrefRow(title: "Ensaios no calendário", key: Prefs.colorRehearsals, fallback: Palette.rehearsal)
                    ColorPrefRow(title: "Sistema (acordes e o resto)", key: Prefs.colorSystem)
                }
                BackupSection()
                AutoBackupSection()
                Section("Sobre") {
                    LabeledContent("Versão", value: BuildInfo.description)
                }
            }
            .navigationTitle("Configurações")
            .toolbar { Button("Fechar") { dismiss() } }
        }
    }
}

/// Restaurar um .zip (backup ou repertório recebido): novas entram, iguais são ignoradas e, para
/// conflitos, o usuário escolhe manter, substituir ou guardar as duas.
struct RestoreFlow: ViewModifier {
    @Environment(LibraryModel.self) private var library
    @Binding var importing: Bool
    var incoming: Binding<URL?> = .constant(nil)
    @State private var pending: LibraryFiles.OpenedBackup?
    @State private var pendingConflicts = 0
    @State private var message: String?

    private var pendingShown: Binding<Bool> { Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }) }
    private var messageShown: Binding<Bool> { Binding(get: { message != nil }, set: { if !$0 { message = nil } }) }

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $importing, allowedContentTypes: [.zip, .json], onCompletion: picked)
            .onChange(of: incoming.wrappedValue) { _, url in
                if let url { incoming.wrappedValue = nil; picked(.success(url)) }
            }
            .confirmationDialog("\(pendingConflicts) música(s) do arquivo já existem com outra versão",
                                isPresented: pendingShown, titleVisibility: .visible) {
                Button("Manter as da biblioteca") { resolve(.skip) }
                Button("Substituir pelas do arquivo", role: .destructive) { resolve(.replace) }
                Button("Manter as duas") { resolve(.keepBoth) }
                Button("Cancelar", role: .cancel) { pending = nil }
            }
            .alert("Cifras", isPresented: messageShown) { Button("OK") { message = nil } } message: { Text(message ?? "") }
    }

    private func picked(_ result: Result<URL, Error>) {
        do {
            let opened = try library.openBackup(result.get())
            let plan = BackupPlanner.plan(opened.data, existing: library.data.songs)
            if plan.conflicts.isEmpty {
                finish(try library.restore(opened, strategy: .skip))
            } else {
                pendingConflicts = plan.conflicts.count
                pending = opened
            }
        } catch { message = error.localizedDescription }
    }

    private func resolve(_ strategy: ConflictStrategy) {
        guard let backup = pending else { return }
        pending = nil
        do { finish(try library.restore(backup, strategy: strategy)) } catch { message = error.localizedDescription }
    }

    private func finish(_ merge: BackupPlanner.Merge) {
        message = "Pronto: \(merge.addedSongs) música(s) nova(s), \(merge.replacedSongs) substituída(s), "
            + "\(merge.newScoreIds.count) partitura(s) nova(s)."
    }
}

extension View {
    func restoreFlow(importing: Binding<Bool>, incoming: Binding<URL?> = .constant(nil)) -> some View {
        modifier(RestoreFlow(importing: importing, incoming: incoming))
    }
}

/// Backup e restauração (4.10): .zip no mesmo formato do Android.
struct BackupSection: View {
    @Environment(LibraryModel.self) private var library
    @State private var backupURL: URL?
    @State private var importing = false
    @State private var error: String?

    var body: some View {
        Section {
            Button("Fazer backup", systemImage: "archivebox") {
                do { backupURL = try library.makeBackup() } catch { self.error = error.localizedDescription }
            }
            if let backupURL {
                ShareLink(item: backupURL) {
                    Label("Enviar \(backupURL.lastPathComponent) (Google Drive, Arquivos…)", systemImage: "square.and.arrow.up")
                }
            }
            Button("Restaurar backup", systemImage: "arrow.counterclockwise") { importing = true }
        } header: {
            Text("Backup e restauração")
        } footer: {
            Text("O backup é um .zip no mesmo formato do app Android. As 5 últimas cópias ficam em Arquivos → No Meu iPad → Cifras → backups.")
        }
        .restoreFlow(importing: $importing)
        .alert("Cifras", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
}

/// Versão deste app: número e etapa vêm de `App/version.txt`; a compilação é o número da execução no GitHub.
enum BuildInfo {
    static var version: String { line(0) ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") }
    static var stage: String? { line(1) }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }

    static var description: String {
        "\(version)" + (stage.map { " (\($0))" } ?? "") + " · compilação \(build)"
    }

    private static func line(_ i: Int) -> String? {
        guard let url = Bundle.main.url(forResource: "version", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.indices.contains(i) && !lines[i].isEmpty ? lines[i] : nil
    }
}

/// Escolha de cor guardada nas preferências (número ARGB em texto); "Padrão" volta à cor original.
struct ColorPrefRow: View {
    let title: String
    let key: String
    let fallback: Color
    @AppStorage private var stored: String

    init(title: String, key: String, fallback: Color = Palette.orange) {
        self.title = title; self.key = key; self.fallback = fallback
        _stored = AppStorage(wrappedValue: "", key)
    }

    var body: some View {
        HStack {
            ColorPicker(title, selection: Binding(
                get: { Color(pref: stored) ?? fallback },
                set: { stored = String($0.argb) }
            ), supportsOpacity: false)
            if !stored.isEmpty { Button("Padrão") { stored = "" }.buttonStyle(.bordered) }
        }
    }
}
