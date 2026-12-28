import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @State private var opening: LibraryBook?
    @State private var showImporter = false
    @State private var showFavoritesOnly = false
    @State private var importError: String?

    private var shown: [LibraryBook] {
        showFavoritesOnly ? library.sortedLibrary.filter(\.isFavorite) : library.sortedLibrary
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary
                    if library.books.isEmpty {
                        emptyState
                    } else {
                        ForEach(shown) { book in LibraryRow(book: book) { opening = book } }
                        if shown.isEmpty && showFavoritesOnly {
                            Text("No favorites yet — tap the star on a book.")
                                .foregroundStyle(Palette.secondary).font(FolioFont.ui(14))
                        }
                    }
                    if let importError { Text(importError).foregroundStyle(Palette.danger).font(FolioFont.ui(13)) }
                }
                .padding(20)
            }
            .background(Palette.background)
            .navigationTitle("Library").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Toggle("Favorites", isOn: $showFavoritesOnly).toggleStyle(.button)
                        .tint(Palette.accent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showImporter = true } label: { Image(systemName: "square.and.arrow.down") }
                }
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.pdf, .plainText, .data],
                          allowsMultipleSelection: false) { result in
                guard case .success(let urls) = result, let url = urls.first else { return }
                Task {
                    do { _ = try await library.importFile(from: url) }
                    catch { importError = error.localizedDescription }
                }
            }
            .sheet(item: $opening) { ReaderView(book: $0) }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(library.books.count) book\(library.books.count == 1 ? "" : "s") · \(ByteCountFormatter.string(fromByteCount: library.totalBytes, countStyle: .file)) on device")
                .font(FolioFont.ui(13)).foregroundStyle(Palette.secondary)
            Text("Everything here works offline.")
                .font(FolioFont.serif(20, weight: .semibold)).foregroundStyle(Palette.text)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "books.vertical").font(.largeTitle).foregroundStyle(Palette.accent)
            Text("Your shelf is empty.").font(FolioFont.serif(18, weight: .semibold)).foregroundStyle(Palette.text)
            Text("Download from Discover, or import a PDF / EPUB / TXT from Files.")
                .font(FolioFont.ui(14)).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
            Button("Import from Files") { showImporter = true }.buttonStyle(GhostButtonStyle())
        }
        .frame(maxWidth: .infinity).padding(30).folioCard()
    }
}

private struct LibraryRow: View {
    let book: LibraryBook
    let onOpen: () -> Void
    @Environment(LibraryStore.self) private var library
    @State private var confirmingDelete = false

    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(title: book.title, author: book.author, coverURL: nil, width: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title).font(FolioFont.ui(14, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(2)
                Text(book.author.isEmpty ? "Imported file" : book.author)
                    .font(FolioFont.ui(12)).foregroundStyle(Palette.secondary).lineLimit(1)
                if book.progress > 0.01 {
                    ProgressBar(fraction: book.progress).frame(width: 140)
                    Text("\(book.percentRead)% read").font(FolioFont.ui(11)).foregroundStyle(Palette.secondary)
                } else {
                    Text("\(book.fileExtension.uppercased()) · \(book.displaySize)").font(FolioFont.ui(11)).foregroundStyle(Palette.secondary)
                }
            }
            Spacer()
            Button { library.toggleFavorite(id: book.id) } label: {
                Image(systemName: book.isFavorite ? "star.fill" : "star").foregroundStyle(book.isFavorite ? Palette.accent : Palette.secondary)
            }
            Button("Open", action: onOpen).buttonStyle(GhostButtonStyle())
            Button { confirmingDelete = true } label: { Image(systemName: "trash") }.foregroundStyle(Palette.secondary)
        }
        .folioCard()
        .confirmationDialog("Remove “\(book.title)”?", isPresented: $confirmingDelete) {
            Button("Remove file", role: .destructive) { library.delete(id: book.id) }
            Button("Cancel", role: .cancel) {}
        }
    }
}
