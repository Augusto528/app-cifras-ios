import SwiftUI

@main
struct CifrasApp: App {
    @State private var library = LibraryModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .tint(Palette.orange)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active || phase == .background { AutoBackupStore.run(library) }
                }
        }
    }
}
