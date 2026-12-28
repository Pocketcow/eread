import SwiftUI

struct SettingsView: View {
    @Environment(ReaderPreferences.self) private var prefs
    @Environment(LibraryStore.self) private var library

    var body: some View {
        @Bindable var prefs = prefs
        NavigationStack {
            Form {
                Section("LibGen mirror") {
                    Picker("Preferred mirror", selection: $prefs.mirror) {
                        ForEach(LibGenService.defaultMirrors, id: \.self) { Text($0).tag($0) }
                    }
                    Text("Search and downloads try this mirror first, then the others.")
                        .font(FolioFont.ui(12)).foregroundStyle(.secondary)
                }
                Section("Reader") {
                    Picker("Appearance", selection: $prefs.readerTheme) {
                        ForEach(ReaderTheme.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    VStack(alignment: .leading) {
                        Text("Text size — \(Int(prefs.fontSize)) pt")
                        Slider(value: $prefs.fontSize, in: 15...24, step: 1)
                    }
                }
                Section("Library") {
                    LabeledContent("Books", value: "\(library.books.count)")
                    LabeledContent("On device", value: ByteCountFormatter.string(fromByteCount: library.totalBytes, countStyle: .file))
                    Text("Files live in Documents/Library/ on this device. No account, no sync, no cloud.")
                        .font(FolioFont.ui(12)).foregroundStyle(.secondary)
                }
                Section("About") {
                    LabeledContent("Version", value: "0.1.0")
                    Text("FOLIO searches LibGen mirrors and renders PDF, EPUB and TXT locally. "
                         + "LibGen is a volunteer index of shared files — check your local rules before downloading, "
                         + "and prefer editions you own or that are public domain.")
                        .font(FolioFont.ui(12)).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
        }
    }
}
