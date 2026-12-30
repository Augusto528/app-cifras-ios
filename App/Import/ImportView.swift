import CifrasCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Importar (4.7): colar texto, um ou vários links, navegar num site, foto da câmera ou da galeria, PDF de cifra. Termina na prévia.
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
    @State private var linksMode = false
    @State private var batch: [SongLink]?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Buscar no Cifra Club", systemImage: "magnifyingglass") { web = URL(string: "https://www.cifraclub.com.br/") }
                    Picker("Modo", selection: $linksMode) {
                        Text("Colar texto").tag(false); Text("Links de sites").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if linksMode { linksSection } else { textSections }
                if working { HStack { ProgressView(); Text("Lendo…") } }
            }
            .navigationTitle("Importar música")
            .onAppear { if text.isEmpty, address.isEmpty, let initialText { take(initialText) } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                if linksMode {
                    // Na barra, e não no formulário, para o teclado não cobrir.
                    ToolbarItem(placement: .confirmationAction) {
                        let links = SongLink.findAll(in: address)
                        Button(links.count > 1 ? "Importar \(links.count) músicas" : "Importar") { batch = links }.disabled(links.isEmpty)
                    }
                }
            }
            .navigationDestination(item: $draft) { ImportPreviewView(draft: $0, folderId: folderId, onSaved: { _ in dismiss() }) }
            .navigationDestination(item: $batch) { LinkBatchView(links: $0, folderId: folderId, onDone: { dismiss() }) }
            .sheet(item: $web) { url in
                WebImportView(startURL: url) { found, page in
                    let link = page.flatMap { SongLink($0.absoluteString) }
                    draft = link?.draft(pageText: found) ?? TextImporter.import(found, sourceUrl: page?.absoluteString)
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { image in
                    if let cg = OcrReader.upright(image) {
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
                    guard let data = try await item.loadTransferable(type: Data.self), let img = UIImage(data: data).flatMap(OcrReader.upright)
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

    private var textSections: some View {
        Group {
            Section("Colar texto") {
                Button("Colar da área de transferência", systemImage: "doc.on.clipboard") {
                    if let pasted = UIPasteboard.general.string { take(pasted) }
                }
                TextEditor(text: $text).font(.system(size: 15, design: .monospaced)).frame(minHeight: 200)
                Button("Ler cifra", action: readText).disabled(!text.isNotBlankUI)
            }
            Section {
                Button("Fotografar cifra", systemImage: "camera") { camera = true }
                PhotosPicker(selection: $photo, matching: .images) { Label("Foto da galeria", systemImage: "photo") }
                Button("PDF de cifra (até \(OcrReader.maxPdfPages) páginas)", systemImage: "doc.richtext") { pickPDF = true }
            } header: { Text("Ler de imagem (OCR)") } footer: {
                Text("A leitura confere acordes e letra, mas revise o texto na prévia antes de salvar.")
            }
        }
    }

    @ViewBuilder private var linksSection: some View {
        let links = SongLink.findAll(in: address)
        Section {
            TextField("https://…", text: $address, axis: .vertical).lineLimit(3...10)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            PasteButton(payloadType: String.self) { pasted in
                Task { @MainActor in address += (address.isEmpty ? "" : "\n") + pasted.joined(separator: "\n") }
            }
            ForEach(links, id: \.url) { l in
                VStack(alignment: .leading) {
                    Text(l.title.isEmpty ? l.url : l.title).font(.headline).lineLimit(1)
                    Text([l.site.name, l.artist].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if links.count == 1 { Button("Abrir no navegador do app", systemImage: "safari") { web = URL(string: links[0].url) } }
        } header: { Text("Um ou mais links, um por linha") } footer: {
            Text("Cifra Club, Músicas para Missa, Banana Cifras e outros sites. O tom e o capotraste escolhidos no link do Cifra Club são mantidos.")
        }
    }

    /// Texto colado ou recebido: se for só um link (até 3 linhas), vai para o modo Links.
    private func take(_ incoming: String) {
        let lines = incoming.split(whereSeparator: \.isNewline).count
        if lines <= 3, !SongLink.findAll(in: incoming).isEmpty { address = incoming; linksMode = true } else { text = incoming }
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
    /// Na importação de vários links: "Revisar 1 de 5", com Pular e Salvar todas.
    var batch: Batch?
    var onSaved: (ImportDraft) -> Void

    struct Batch {
        let title: String
        /// Categoria escolhida; vale para as próximas do lote.
        let category: Binding<String?>
        let skip: (ImportDraft) -> Void
        let saveAll: (ImportDraft) -> Void
    }

    @State private var ownCategory: String?
    @State private var newCategory = ""
    @State private var namingCategory = false
    @State private var width: CGFloat = 0
    private var category: Binding<String?> { batch?.category ?? $ownCategory }
    @Environment(LibraryModel.self) private var library
    @State private var error: String?
    @State private var duplicate: SongSummary?

    var body: some View {
        let wide = width > 900
        let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        // Tela larga: campos à esquerda, cifra formatada à direita.
        layout {
            form
            if wide {
                Divider()
                ScrollView([.vertical, .horizontal]) {
                    ChordSheetView(content: ChordSheetTextParser.parse(draft.body).content, fontSize: 16)
                        .padding(24).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: width / 2)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle(batch?.title ?? "Prévia")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let batch {
                    Button("Pular") { batch.skip(draft) }
                    Button("Salvar todas") {
                        if draft.title.isNotBlankUI { batch.saveAll(draft) } else { error = "Informe o título" }
                    }
                }
                Button(batch == nil ? "Salvar na biblioteca" : "Salvar", action: save)
            }
        }
        .alert("Nova categoria", isPresented: $namingCategory) {
            TextField("Ex.: Louvor, Natal", text: $newCategory)
            Button("Criar") { if newCategory.isNotBlankUI { category.wrappedValue = try? library.createCategory(newCategory) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("Essa música já existe", isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } }),
                            titleVisibility: .visible, presenting: duplicate) { existing in
            Button("Substituir") { persist(replacing: existing.id) }
            Button("Como versão") { persist(versionOf: existing.versionRoot) }
            Button("Separada") { persist() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("\"\($0.title)\" já está na biblioteca.") }
    }

    private var form: some View {
        Form {
            if let error { Text(error).foregroundStyle(.red) }
            Section {
                TextField("Título *", text: $draft.title)
                TextField("Artista", text: $draft.artist)
                TextField("Tom (Ex.: C, F#, Bb, Am)", text: $draft.key).textInputAutocapitalization(.sentences).autocorrectionDisabled()
                Stepper("Capotraste: \(draft.capo == 0 ? "sem" : "\(draft.capo)ª casa")", value: $draft.capo, in: 0...12)
                TextField("Afinação", text: $draft.tuning)
                Picker("Categoria", selection: category) {
                    Text("Nenhuma").tag(String?.none)
                    ForEach(library.data.groups.sorted { $0.position < $1.position }) { Text($0.name).tag(String?.some($0.id)) }
                }
                Button("Nova categoria", systemImage: "plus") { newCategory = ""; namingCategory = true }
                TextField("Link para ouvir (opcional)", text: Binding(get: { draft.listenUrl ?? "" }, set: { draft.listenUrl = $0 }))
                    .keyboardType(.URL).textInputAutocapitalization(.never)
            }
            Section("Cifra") {
                TextEditor(text: $draft.body).font(.system(size: 15, design: .monospaced))
                    .autocorrectionDisabled().textInputAutocapitalization(.never).frame(minHeight: 400)
            }
        }
    }

    private func save() {
        guard draft.title.isNotBlankUI else { error = "Informe o título"; return }
        draft.key = LibrarySearch.normalizeKey(draft.key)
        guard draft.key.isEmpty || TextImporter.isValidKey(draft.key) else { error = "Use um tom como C, F#, Bb ou Am"; return }
        error = nil
        if let existing = findDuplicate(in: library.summaries, title: draft.title, artist: draft.artist) {
            duplicate = existing
        } else {
            persist()
        }
    }

    private func persist(replacing id: String? = nil, versionOf: String? = nil) {
        let song = draft.makeSong(previous: id.flatMap(library.song), versionOf: versionOf, groupId: category.wrappedValue,
                                  folderId: folderId, now: LibraryModel.nowMs)
        do { try library.save(song); onSaved(draft) } catch { self.error = error.localizedDescription }
    }
}
