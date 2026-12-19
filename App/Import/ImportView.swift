import CifrasCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Importar (4.7): colar texto, abrir um site, foto da câmera ou da galeria, PDF de cifra. Termina na prévia.
struct ImportView: View {
    var folderId: String?
    /// Texto recebido de um arquivo aberto "com Cifras".
    var initialText: String?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var address = ""
    @State private var web: URL?
    @State private var photo: PhotosPickerItem?
    @State private var camera = false
    @State private var pickPDF = false
    @State private var working = false
    @State private var error: String?
    @State private var draft: ImportDraft?

    var body: some View {
        NavigationStack {
            Form {
                Section("Colar texto") {
                    Button("Colar da área de transferência", systemImage: "doc.on.clipboard") {
                        text = UIPasteboard.general.string ?? text
                    }
                    TextEditor(text: $text).font(.system(size: 15, design: .monospaced)).frame(minHeight: 200)
                    Button("Ler cifra", action: readText).disabled(!text.isNotBlankUI)
                }
                Section("Link de um site") {
                    TextField("Endereço da música", text: $address)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Abrir aqui no app", systemImage: "safari") { openAddress() }.disabled(!address.isNotBlankUI)
                    Button("Buscar no Cifra Club", systemImage: "magnifyingglass") { web = URL(string: "https://www.cifraclub.com.br/") }
                }
                Section {
                    Button("Fotografar cifra", systemImage: "camera") { camera = true }
                    PhotosPicker(selection: $photo, matching: .images) { Label("Foto da galeria", systemImage: "photo") }
                    Button("PDF de cifra (até \(OcrReader.maxPdfPages) páginas)", systemImage: "doc.richtext") { pickPDF = true }
                } header: { Text("Ler de imagem (OCR)") } footer: {
                    Text("A leitura confere acordes e letra, mas revise o texto na prévia antes de salvar.")
                }
                if working { HStack { ProgressView(); Text("Lendo…") } }
            }
            .navigationTitle("Importar música")
            .onAppear { if text.isEmpty, let initialText { text = initialText } }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .navigationDestination(item: $draft) { ImportPreviewView(draft: $0, folderId: folderId, onSaved: { dismiss() }) }
            .sheet(item: $web) { url in
                WebImportView(startURL: url) { found, page in
                    var d = TextImporter.import(found, sourceUrl: page?.absoluteString)
                    d.sourceUrl = page?.absoluteString
                    draft = d
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { image in
                    if let cg = image.cgImage {
                        nonisolated(unsafe) let picture = cg
                        ocr { try OcrReader.text(from: [picture]) }
                    }
                }.ignoresSafeArea()
            }
            .fileImporter(isPresented: $pickPDF, allowedContentTypes: [.pdf]) { result in
                if case .success(let url) = result { ocr { try OcrReader.text(fromPDF: url) } }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                ocr {
                    guard let data = try await item.loadTransferable(type: Data.self), let img = UIImage(data: data)?.cgImage
                    else { throw OcrReader.OcrError.unreadable }
                    return try OcrReader.text(from: [img])
                }
            }
            .alert("Importar", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }

    private func readText() { draft = TextImporter.import(text) }

    private func openAddress() {
        let raw = address.trimmingCharacters(in: .whitespaces)
        web = URL(string: raw.hasPrefix("http") ? raw : "https://\(raw)")
    }

    private func ocr(_ work: @escaping @Sendable () async throws -> String) {
        working = true
        Task {
            do {
                let found = try await Task.detached(operation: work).value
                draft = TextImporter.import(found)
            } catch { self.error = error.localizedDescription }
            working = false
            photo = nil
        }
    }
}

extension URL: @retroactive Identifiable { public var id: String { absoluteString } }
extension ImportDraft: @retroactive Identifiable { public var id: String { title + artist + body.prefix(40) } }
extension ImportDraft: @retroactive Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Câmera para fotografar a cifra.
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// Prévia da importação: revisar os campos e salvar. Música repetida pergunta o que fazer.
struct ImportPreviewView: View {
    @State var draft: ImportDraft
    var folderId: String?
    var onSaved: () -> Void

    @Environment(LibraryModel.self) private var library
    @State private var error: String?
    @State private var duplicate: SongSummary?

    var body: some View {
        Form {
            Section {
                TextField("Título *", text: $draft.title)
                TextField("Artista", text: $draft.artist)
                TextField("Tom (Ex.: C, F#, Bb, Am)", text: $draft.key).textInputAutocapitalization(.characters)
                Stepper("Capotraste: \(draft.capo == 0 ? "sem" : "\(draft.capo)ª casa")", value: $draft.capo, in: 0...12)
                TextField("Afinação", text: $draft.tuning)
                TextField("Link para ouvir (opcional)", text: Binding(get: { draft.listenUrl ?? "" }, set: { draft.listenUrl = $0 }))
                    .keyboardType(.URL).textInputAutocapitalization(.never)
            }
            Section("Cifra") {
                TextEditor(text: $draft.body).font(.system(size: 15, design: .monospaced))
                    .autocorrectionDisabled().textInputAutocapitalization(.never).frame(minHeight: 400)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Prévia")
        .toolbar { Button("Salvar na biblioteca", action: save) }
        .confirmationDialog("Essa música já existe", isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } }),
                            titleVisibility: .visible, presenting: duplicate) { existing in
            Button("Substituir") { persist(replacing: existing.id) }
            Button("Como versão") { persist(versionOf: existing.versionRoot) }
            Button("Separada") { persist() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("\"\($0.title)\" já está na biblioteca.") }
    }

    private func save() {
        guard draft.title.isNotBlankUI else { error = "Informe o título"; return }
        let key = draft.key.trimmingCharacters(in: .whitespaces)
        guard key.isEmpty || TextImporter.isValidKey(key) else { error = "Use um tom como C, F#, Bb ou Am"; return }
        error = nil
        if let existing = findDuplicate(in: library.data.songs.map(\.summary), title: draft.title, artist: draft.artist) {
            duplicate = existing
        } else {
            persist()
        }
    }

    private func persist(replacing id: String? = nil, versionOf: String? = nil) {
        let song = draft.makeSong(previous: id.flatMap(library.song), versionOf: versionOf,
                                  folderId: folderId, now: LibraryModel.nowMs)
        do { try library.save(song); onSaved() } catch { self.error = error.localizedDescription }
    }
}
