import CifrasCore
import SwiftUI

/// Editor de música (4.8): campos da música e a cifra em texto, como no Android.
/// Nova música: já entra na pasta aberta, se houver.
struct SongEditorView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss

    let original: Song?
    var folderId: String?
    var onSaved: (Song) -> Void = { _ in }

    @State private var title = ""
    @State private var artist = ""
    @State private var key = ""
    @State private var capo = 0
    @State private var tuning = ""
    @State private var bpm = ""
    @State private var duration = ""
    @State private var listenUrl = ""
    @State private var notes = ""
    @State private var sheet = ""
    @State private var loaded = false
    @State private var error: String?
    @State private var confirmDiscard = false
    @State private var confirmDelete = false

    private var startText: String { original.map { ChordSheetFormatter.format($0.content) } ?? "" }

    private var changed: Bool {
        guard let o = original else { return title.isNotBlankUI || sheet.isNotBlankUI }
        return title != o.title || artist != o.artist || key != (o.originalKey ?? "") || capo != o.capo
            || tuning != (o.tuning ?? "") || bpm != (o.bpm.map(String.init) ?? "")
            || duration != (o.durationSeconds.map(formatDuration) ?? "") || listenUrl != (o.listenUrl ?? "")
            || notes != o.notes || sheet != startText
    }

    private var form: some View {
        Form {
            Section {
                TextField("Título *", text: $title)
                TextField("Artista", text: $artist)
                TextField("Tom original (Ex.: G, Am, F#)", text: $key)
                    .textInputAutocapitalization(.sentences).autocorrectionDisabled()
                Stepper("Capotraste: \(capo == 0 ? "sem" : "\(capo)ª casa")", value: $capo, in: 0...12)
                TextField("Afinação (Padrão)", text: $tuning)
                TextField("BPM (Ex.: 90)", text: $bpm).keyboardType(.numberPad)
                VStack(alignment: .leading) {
                    TextField("Duração (Ex.: 3:30)", text: $duration).keyboardType(.numbersAndPunctuation)
                    Text("Com a duração, a rolagem ajusta a velocidade sozinha.").font(.caption).foregroundStyle(.secondary)
                }
                TextField("Link para ouvir (Ex.: link do YouTube)", text: $listenUrl)
                    .keyboardType(.URL).textInputAutocapitalization(.never)
                TextField("Anotações (Ex.: repetir o refrão 2x, entrada no 4)", text: $notes, axis: .vertical)
            }
            Section("Cifra (acordes sobre a letra, [Refrão] para as partes)") {
                TextEditor(text: $sheet)
                    .font(.system(size: 16, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .frame(minHeight: 420)
            }
            if original != nil {
                Section {
                    Button("Excluir música", role: .destructive) { confirmDelete = true }
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            form
                .navigationTitle(original == nil ? "Nova música" : "Editar")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Voltar") { if changed { confirmDiscard = true } else { dismiss() } }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Salvar", action: save) }
                }
                .interactiveDismissDisabled(changed)
                .confirmationDialog("Descartar alterações?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                    Button("Descartar", role: .destructive) { dismiss() }
                    Button("Continuar editando", role: .cancel) {}
                }
                .confirmationDialog("Excluir \"\(title)\"?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Excluir", role: .destructive) {
                        if let id = original?.id { try? library.update { $0.deleteSongs([id]) } }
                        dismiss()
                    }
                }
                .alert("Não foi possível salvar", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                    Button("OK") { error = nil }
                } message: { Text(error ?? "") }
                .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let o = original else { return }
        title = o.title; artist = o.artist; key = o.originalKey ?? ""; capo = o.capo; tuning = o.tuning ?? ""
        bpm = o.bpm.map(String.init) ?? ""; duration = o.durationSeconds.map(formatDuration) ?? ""
        listenUrl = o.listenUrl ?? ""; notes = o.notes; sheet = startText
    }

    private func save() {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { error = "O título é obrigatório."; return }
        let parsed = ChordSheetTextParser.parse(sheet)
        // "Tom:" e "Capo" escritos no meio da cifra valem quando o campo está vazio.
        let cleanKey = key.isNotBlankUI ? LibrarySearch.normalizeKey(key) : parsed.key ?? ""
        guard cleanKey.isEmpty || TextImporter.isValidKey(cleanKey) else {
            error = "Use um tom como C, F#, Bb ou Am."; return
        }
        let cleanDuration = duration.trimmingCharacters(in: .whitespaces)
        guard cleanDuration.isEmpty || parseDuration(cleanDuration) != nil else {
            error = "Use a duração como 3:30."; return
        }
        var s = original ?? Song(title: cleanTitle)
        if original == nil, let folderId { s.folderIds = [folderId] }
        s.title = cleanTitle
        s.artist = artist.trimmingCharacters(in: .whitespaces)
        s.originalKey = cleanKey.isEmpty ? nil : cleanKey
        s.capo = capo == 0 ? min(parsed.capo ?? 0, 12) : capo
        s.tuning = tuning.trimmingCharacters(in: .whitespaces).isEmpty ? nil : tuning
        s.bpm = Int(bpm.trimmingCharacters(in: .whitespaces))
        s.durationSeconds = cleanDuration.isEmpty ? nil : parseDuration(cleanDuration)
        s.listenUrl = listenUrl.trimmingCharacters(in: .whitespaces).isEmpty ? nil : listenUrl
        s.notes = notes
        s.content = parsed.content
        do {
            try library.save(s)
            onSaved(library.song(s.id) ?? s)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension String {
    var isNotBlankUI: Bool { !trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
