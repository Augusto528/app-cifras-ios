import SwiftUI

/// As quatro abas do app (4.1): Cifras, Partituras, Repertórios e Acordes.
struct RootView: View {
    @AppStorage(Prefs.theme) private var theme = "system"

    var body: some View {
        TabView {
            Tab("Cifras", systemImage: "music.note.list") { LibraryScreen() }
            Tab("Partituras", systemImage: "doc.richtext") { ComingSoon(title: "Partituras") }
            Tab("Repertórios", systemImage: "list.bullet.rectangle") { ComingSoon(title: "Repertórios") }
            Tab("Acordes", systemImage: "guitars") { ComingSoon(title: "Acordes") }
        }
        .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
    }
}

/// Lugar reservado das telas que chegam nas próximas etapas.
struct ComingSoon: View {
    let title: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView("Em breve", systemImage: "hammer",
                                   description: Text("A tela de \(title) chega numa das próximas etapas."))
                .navigationTitle(title)
        }
    }
}
