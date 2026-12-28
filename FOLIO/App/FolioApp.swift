import SwiftUI

@main
struct FolioApp: App {
    @State private var library = LibraryStore()
    @State private var prefs = ReaderPreferences()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(prefs)
                .preferredColorScheme(.dark)
        }
    }
}
