import SwiftUI

struct BookDetailView: View {
    let book: RemoteBook
    let onDownloaded: (LibraryBook) -> Void
    @Environment(LibraryStore.self) private var library
    @Environment(ReaderPreferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss
    @State private var detail: RemoteBook?
    @State private var downloadProgress: Double?
    @State private var errorText: String?

    private var shown: RemoteBook { detail ?? book }
    private var existing: LibraryBook? { library.book(id: book.id) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 16) {
                        BookCoverView(title: shown.title, author: shown.author, coverURL: shown.coverURL, width: 120)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(shown.title).font(FolioFont.serif(20, weight: .bold)).foregroundStyle(Palette.text)
                            Text(shown.displayAuthor).font(FolioFont.ui(14)).foregroundStyle(Palette.secondary)
                            if let y = shown.year { Text("Published \(y)").font(FolioFont.ui(13)).foregroundStyle(Palette.secondary) }
                            if let p = shown.pages { Text("\(p) pages").font(FolioFont.ui(13)).foregroundStyle(Palette.secondary) }
                        }
                    }
                    metadata
                    if let existing {
                        Button("Open in reader") { dismiss(); onDownloaded(existing) }.buttonStyle(PrimaryButtonStyle())
                        Button("Remove from library") { library.delete(id: existing.id) }.buttonStyle(GhostButtonStyle())
                    } else if let p = downloadProgress {
                        VStack(spacing: 8) {
                            ProgressBar(fraction: p)
                            Text("Downloading… \(Int(p * 100))%").font(FolioFont.ui(13)).foregroundStyle(Palette.secondary)
                        }
                    } else {
                        Button("Download (\(shown.displaySize))", action: download).buttonStyle(PrimaryButtonStyle())
                            .disabled(!shown.isReadableInApp ? false : false)
                        if !shown.isReadableInApp {
                            Text(".\(shown.fileExtension) downloads fine, but only PDF, EPUB and TXT open in the reader yet.")
                                .font(FolioFont.ui(12)).foregroundStyle(Palette.secondary)
                        }
                    }
                    if let errorText { Text(errorText).foregroundStyle(Palette.danger).font(FolioFont.ui(13)) }
                    Text("MD5 \(shown.id)").font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.secondary)
                }
                .padding(20)
            }
            .background(Palette.background)
            .navigationTitle("Book").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .task { if detail == nil, let d = try? await service.detail(md5: book.id) { detail = d } }
        }
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Details").font(FolioFont.ui(15, weight: .semibold)).foregroundStyle(Palette.text)
            ForEach(rows, id: \.0) { key, value in
                HStack { Text(key).foregroundStyle(Palette.secondary).frame(width: 110, alignment: .leading)
                    Text(value).foregroundStyle(Palette.text) }
                    .font(FolioFont.ui(14))
            }
        }
        .folioCard()
    }
    private var rows: [(String, String)] {
        var r: [(String, String)] = []
        if !shown.publisher.isEmpty { r.append(("Publisher", shown.publisher)) }
        if !shown.language.isEmpty { r.append(("Language", shown.language.capitalized)) }
        if !shown.fileExtension.isEmpty { r.append(("Format", shown.fileExtension.uppercased())) }
        r.append(("Size", shown.displaySize))
        return r
    }

    private var service: LibGenService {
        LibGenService(mirrors: [prefs.mirror] + LibGenService.defaultMirrors.filter { $0 != prefs.mirror })
    }

    private func download() {
        downloadProgress = 0; errorText = nil
        Task {
            do {
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("\(shown.id).\(shown.fileExtension)")
                try await service.download(shown, to: tmp) { p in
                    Task { @MainActor in downloadProgress = p }
                }
                let entry = try library.registerDownload(shown, fileURL: tmp)
                downloadProgress = nil; dismiss(); onDownloaded(entry)
            } catch { errorText = "Download failed: \(error.localizedDescription)"; downloadProgress = nil }
        }
    }
}
