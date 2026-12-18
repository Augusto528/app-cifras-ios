import SwiftUI

@main
struct CifrasApp: App {
    @State private var library = LibraryModel()

    var body: some Scene {
        WindowGroup {
            DemoView()
                .environment(library)
                .tint(Palette.orange)
        }
    }
}
