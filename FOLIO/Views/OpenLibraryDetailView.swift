import SwiftUI

/// OpenLibrary is metadata + cover only, so the bridge to files is a LibGen
/// search by author + title. Results reuse BookDetailView (download + open).
struct OpenLibraryDetailView: View {
    let book: OpenLibraryBook
    let onDownloaded: (LibraryBook) -> Void
    @Environment(ReaderPreferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss
    @State private var files: [RemoteBook]?
    @State private var isSearching = false
    @State private var errorText: String?
    @State private var selected: RemoteBook?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 16) {
                        BookCoverView(title: book.title, author: book.displayAuthors, coverURL: book.coverURL, width: 120)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(book.title).font(FolioFont.serif(20, weight: .bold)).foregroundStyle(Palette.text)
                            Text(book.displayAuthors).font(FolioFont.ui(14)).foregroundStyle(Palette.secondary)
                            if let y = book.firstPublishYear {
                                Text("First published \(y)").font(FolioFont.ui(13)).foregroundStyle(Palette.secondary)
                            }
                            Text("Open Library · \(book.id)").font(FolioFont.ui(12)).foregroundStyle(Palette.secondary)
                        }
                    }
                    if !book.languages.isEmpty {
                        Text("Languages: \(book.languages.joined(separator: ", "))")
                            .font(FolioFont.ui(13)).foregroundStyle(Palette.secondary)
                    }
                    Divider().background(Palette.hairline)
                    Text("Files").font(FolioFont.ui(15, weight: .semibold)).foregroundStyle(Palette.text)
                    if isSearching {
                        ProgressView("Searching LibGen for “\(book.libgenQuery)”…").frame(maxWidth: .infinity)
                    } else if let files {
                        if files.isEmpty {
                            Text("No LibGen files for this title. Try the LibGen tab with fewer words.")
                                .font(FolioFont.ui(13)).foregroundStyle(Palette.secondary)
                        } else {
                            ForEach(files) { file in
                                Button { selected = file } label: { ResultRowSummary(book: file) }.buttonStyle(.plain)
                            }
                        }
                    } else {
                        Button("Find files on LibGen", action: findFiles).buttonStyle(PrimaryButtonStyle())
                    }
                    if let errorText { Text(errorText).foregroundStyle(Palette.danger).font(FolioFont.ui(13)) }
                }
                .padding(20)
            }
            .background(Palette.background)
            .navigationTitle("Open Library").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .sheet(item: $selected) { file in BookDetailView(book: file, onDownloaded: { dismiss(); onDownloaded($0) }) }
        }
    }

    private var service: LibGenService {
        LibGenService(mirrors: [prefs.mirror] + LibGenService.defaultMirrors.filter { $0 != prefs.mirror })
    }

    private func findFiles() {
        isSearching = true; errorText = nil
        Task {
            do { files = try await service.search(query: book.libgenQuery) }
            catch { errorText = "LibGen search failed: \(error.localizedDescription)" }
            isSearching = false
        }
    }
}

private struct ResultRowSummary: View {
    let book: RemoteBook
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title).font(FolioFont.ui(14, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(2)
                Text(book.displayAuthor).font(FolioFont.ui(12)).foregroundStyle(Palette.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    if !book.fileExtension.isEmpty { MetaChip(text: book.fileExtension.uppercased()) }
                    if !book.language.isEmpty { MetaChip(text: book.language.capitalized) }
                    MetaChip(text: book.displaySize)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Palette.secondary).font(.caption)
        }
        .folioCard()
    }
}
