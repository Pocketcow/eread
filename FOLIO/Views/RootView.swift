import SwiftUI

/// Tab shell. Reader presentation is local to Discover/Library (sheet from the
/// selected book), so no shared navigation state is needed.
struct RootView: View {
    var body: some View {
        TabView {
            DiscoverView()
                .tabItem { Label("Discover", systemImage: "magnifyingglass") }
            LibraryView()
                .tabItem { Label("Library", systemImage: "books.vertical") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
        }
        .tint(Palette.accent)
    }
}
