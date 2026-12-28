import SwiftUI

struct DiscoverView: View {
    enum Source: String, CaseIterable { case libgen = "LibGen", openLibrary = "Open Library" }
    @Environment(LibraryStore.self) private var library
    @Environment(ReaderPreferences.self) private var prefs
    @State private var query = ""
    @State private var source: Source = .libgen
    @State private var results: [RemoteBook] = []
    @State private var olResults: [OpenLibraryBook] = []
    @State private var isSearching = false
    @State private var errorText: String?
    @State private var extFilter: String? = nil
    @State private var languageFilter: String? = nil
    @State private var selected: RemoteBook?
    @State private var olSelected: OpenLibraryBook?
    @State private var opening: LibraryBook?

    private let extensions: [(String?, String)] = [(nil, "All"), ("pdf", "PDF"), ("epub", "EPUB"), ("txt", "TXT")]
    private let languages: [(String?, String)] = [(nil, "Any language"), ("english", "English"), ("russian", "Russian"), ("german", "German")]

    private var service: LibGenService {
        LibGenService(mirrors: [prefs.mirror] + LibGenService.defaultMirrors.filter { $0 != prefs.mirror })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if !library.continueReading.isEmpty { continueShelf }
                    searchCard
                    if isSearching { ProgressView("Searching \(source.rawValue)…").frame(maxWidth: .infinity).padding() }
                    if let errorText { Text(errorText).foregroundStyle(Palette.danger).font(FolioFont.ui(13)) }
                    resultsList
                }
                .padding(20)
            }
            .background(Palette.background)
            .navigationTitle("Discover")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selected) { book in BookDetailView(book: book, onDownloaded: { opening = $0 }) }
            .sheet(item: $olSelected) { book in OpenLibraryDetailView(book: book, onDownloaded: { opening = $0 }) }
            .sheet(item: $opening) { ReaderView(book: $0) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("FOLIO").font(FolioFont.ui(13, weight: .bold)).foregroundStyle(Palette.accent)
                .tracking(3)
            Text("Find a book.\nKeep it offline.")
                .font(FolioFont.serif(30, weight: .bold)).foregroundStyle(Palette.text)
            Text("Searches \(prefs.mirror) and fails over to other LibGen mirrors.")
                .font(FolioFont.ui(13)).foregroundStyle(Palette.secondary)
        }
    }

    private var continueShelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Continue reading").font(FolioFont.ui(15, weight: .semibold)).foregroundStyle(Palette.text)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(library.continueReading) { book in
                        Button { opening = book } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                BookCoverView(title: book.title, author: book.author, coverURL: nil, width: 96)
                                Text(book.title).font(FolioFont.ui(12, weight: .medium))
                                    .foregroundStyle(Palette.text).lineLimit(2).frame(width: 96, alignment: .leading)
                                ProgressBar(fraction: book.progress).frame(width: 96)
                            }
                        }
                    }
                }
            }
        }
    }

    private var searchCard: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondary)
                TextField("Title, author, or ISBN…", text: $query)
                    .textFieldStyle(.plain).foregroundStyle(Palette.text)
                    .submitLabel(.search)
                    .onSubmit(runSearch)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.secondary) }
                }
            }
            .padding(12).background(Palette.surface2).clipShape(RoundedRectangle(cornerRadius: 12))
            Picker("Source", selection: $source) {
                ForEach(Source.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: source) { _, _ in results = []; olResults = []; errorText = nil }
            if source == .libgen {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(extensions, id: \.1) { ext, label in
                            filterChip(label, isOn: extFilter == ext) { extFilter = ext; runSearch() }
                        }
                    }
                }
                Picker("Language", selection: Binding(get: { languageFilter ?? "" }, set: { languageFilter = $0.isEmpty ? nil : $0 })) {
                    ForEach(languages, id: \.1) { Text($0.1).tag($0.0 ?? "") }
                }
                .pickerStyle(.segmented)
            } else {
                Text("Open Library is metadata + covers — files come from LibGen via the detail view.")
                    .font(FolioFont.ui(12)).foregroundStyle(Palette.secondary)
            }
            Button("Search \(source.rawValue)", action: runSearch).buttonStyle(PrimaryButtonStyle())
                .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || isSearching)
        }
        .folioCard()
    }

    private func filterChip(_ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(FolioFont.ui(13, weight: isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? Palette.background : Palette.text)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(isOn ? Palette.accent : Palette.surface2)
                .clipShape(Capsule())
        }
    }

    @ViewBuilder private var resultsList: some View {
        switch source {
        case .libgen:
            if results.isEmpty && !isSearching {
                Text("Try “Dune”, “Neuromancer”, or an author name.")
                    .foregroundStyle(Palette.secondary).font(FolioFont.ui(14))
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(results.count) result\(results.count == 1 ? "" : "s")")
                        .font(FolioFont.ui(13, weight: .semibold)).foregroundStyle(Palette.secondary)
                    ForEach(results) { book in
                        Button { selected = book } label: { ResultRow(book: book) }
                            .buttonStyle(.plain)
                    }
                }
            }
        case .openLibrary:
            if olResults.isEmpty && !isSearching {
                Text("Try “Dune” or an author name.")
                    .foregroundStyle(Palette.secondary).font(FolioFont.ui(14))
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(olResults.count) result\(olResults.count == 1 ? "" : "s")")
                        .font(FolioFont.ui(13, weight: .semibold)).foregroundStyle(Palette.secondary)
                    ForEach(olResults) { book in
                        Button { olSelected = book } label: { OLResultRow(book: book) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func runSearch() {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isSearching = true; errorText = nil
        Task {
            do {
                switch source {
                case .libgen:
                    results = try await service.search(query: query, fileExtension: extFilter, language: languageFilter)
                    if results.isEmpty { errorText = "No results on any mirror. Try fewer words." }
                case .openLibrary:
                    olResults = try await OpenLibraryService().search(query: query)
                    if olResults.isEmpty { errorText = "No Open Library results. Try fewer words." }
                }
            } catch { errorText = "Search failed: \(error.localizedDescription)" }
            isSearching = false
        }
    }
}

private struct OLResultRow: View {
    let book: OpenLibraryBook
    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(title: book.title, author: book.displayAuthors, coverURL: book.coverURL, width: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title).font(FolioFont.ui(14, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(2)
                Text(book.displayAuthors).font(FolioFont.ui(12)).foregroundStyle(Palette.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    MetaChip(text: "Open Library")
                    if let y = book.firstPublishYear { MetaChip(text: "First published \(y)") }
                    if book.languages.contains("eng") { MetaChip(text: "English editions") }
                }
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Palette.secondary).font(.caption)
        }
        .folioCard()
    }
}

private struct ResultRow: View {
    let book: RemoteBook
    @Environment(LibraryStore.self) private var library
    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(title: book.title, author: book.author, coverURL: book.coverURL, width: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title).font(FolioFont.ui(14, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(2)
                Text(book.displayAuthor).font(FolioFont.ui(12)).foregroundStyle(Palette.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    if !book.fileExtension.isEmpty { MetaChip(text: book.fileExtension.uppercased()) }
                    if !book.language.isEmpty { MetaChip(text: book.language.capitalized) }
                    if let y = book.year { MetaChip(text: "\(y)") }
                    MetaChip(text: book.displaySize)
                    if library.book(id: book.id) != nil { MetaChip(text: "In library") }
                }
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Palette.secondary).font(.caption)
        }
        .folioCard()
    }
}
