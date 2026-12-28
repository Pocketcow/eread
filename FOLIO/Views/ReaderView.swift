import SwiftUI
import UIKit
import PDFKit

/// Full-screen reader. PDF via PDFKit (page-based progress), EPUB/TXT as reflowed
/// serif text on the chosen Paper/Sepia/Ink theme. Progress is saved on close and
/// on every page/chapter change (throttled by the store's atomic JSON write).
struct ReaderView: View {
    let book: LibraryBook
    @Environment(LibraryStore.self) private var library
    @Environment(ReaderPreferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss
    @State private var epub: EPUBDocument?
    @State private var loadError: String?
    @State private var chapterIndex = 0
    @State private var showTOC = false
    @State private var pendingJump: Int?

    private var fileURL: URL { library.filesDirectory.appendingPathComponent(book.localFileName) }
    private var theme: ReaderTheme { prefs.readerTheme }

    var body: some View {
        NavigationStack {
            Group {
                switch book.fileExtension {
                case "pdf": PDFReaderView(book: book, fileURL: fileURL) { library.updateProgress(id: book.id, progress: $0) }
                case "epub": epubReader
                case "mobi": mobiReader
                case "djvu": djvuReader
                case "txt": textReader
                default: unsupported
                }
            }
            .background(theme.background.color)
            .navigationTitle(book.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Library") { library.markOpened(id: book.id); dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { library.toggleFavorite(id: book.id) } label: {
                        Image(systemName: library.book(id: book.id)?.isFavorite == true ? "star.fill" : "star")
                    }
                }
            }
            .task { library.markOpened(id: book.id) }
        }
    }

    @ViewBuilder private var epubReader: some View {
        if let epub {
            if epub.chapters.isEmpty { placeholder("This EPUB has no readable chapters.") }
            else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            ForEach(epub.chapters) { chapter in
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(chapter.title)
                                        .font(FolioFont.serif(20, weight: .bold))
                                        .foregroundStyle(theme.foreground.color)
                                        .id(chapter.id)
                                        .onAppear {
                                            // Chapter reached → resume here next time.
                                            guard epub.chapters.count > 1 else { return }
                                            let p = Double(chapter.id) / Double(epub.chapters.count - 1)
                                            if abs(p - book.progress) > 0.005 {
                                                library.updateProgress(id: book.id, progress: p)
                                            }
                                        }
                                    ForEach(Array(chapter.segments.enumerated()), id: \.offset) { _, segment in
                                        switch segment {
                                        case .text(let text):
                                            Text(text)
                                                .font(FolioFont.serif(CGFloat(prefs.fontSize)))
                                                .foregroundStyle(theme.foreground.color)
                                                .lineSpacing(6)
                                                .textSelection(.enabled)
                                        case .image(let url):
                                            FileImage(url: url)
                                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                        }
                                    }
                                }
                            }
                        }
                        .padding(24)
                    }
                    .onAppear {
                        let start = Int(Double(epub.chapters.count - 1) * min(max(book.progress, 0), 0.99))
                        chapterIndex = start
                        proxy.scrollTo(start, anchor: .top)
                    }
                    .onChange(of: pendingJump) { _, target in
                        if let target { proxy.scrollTo(target, anchor: .top); pendingJump = nil }
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { showTOC = true } label: { Image(systemName: "list.bullet") }
                        }
                    }
                    .sheet(isPresented: $showTOC) {
                        NavigationStack {
                            List(epub.toc) { entry in
                                Button { pendingJump = entry.id; showTOC = false } label: {
                                    Text(entry.title).foregroundStyle(.primary)
                                }
                            }
                            .navigationTitle("Contents").navigationBarTitleDisplayMode(.inline)
                            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showTOC = false } } }
                        }
                        .presentationDetents([.medium, .large])
                    }
                }
            }
        } else if let loadError {
            placeholder(loadError)
        } else {
            ProgressView("Opening EPUB…").task {
                let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("FOLIO/images/\(book.id)", isDirectory: true)
                do { epub = try EPUBReader.load(from: fileURL, imageCache: cache) }
                catch { loadError = error.localizedDescription }
            }
        }
    }

    @State private var mobi: MOBIDocument?

    @ViewBuilder private var mobiReader: some View {
        if let mobi {
            ScrollView {
                Text(mobi.text).font(FolioFont.serif(CGFloat(prefs.fontSize)))
                    .foregroundStyle(theme.foreground.color).lineSpacing(6)
                    .textSelection(.enabled).padding(24)
            }
        } else {
            ProgressView("Opening MOBI…").task {
                mobi = try? MOBIReader.load(from: fileURL)
            }
        }
    }

    @State private var djvu: DJVUDocument?

    @ViewBuilder private var djvuReader: some View {
        if let djvu {
            ScrollView {
                Text(djvu.text).font(FolioFont.serif(CGFloat(prefs.fontSize)))
                    .foregroundStyle(theme.foreground.color).lineSpacing(6)
                    .textSelection(.enabled).padding(24)
            }
        } else {
            ProgressView("Opening DJVU text layer…").task {
                djvu = try? DJVUReader.load(from: fileURL)
            }
        }
    }

    @ViewBuilder private var textReader: some View {
        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            ScrollView {
                Text(text).font(FolioFont.serif(CGFloat(prefs.fontSize)))
                    .foregroundStyle(theme.foreground.color).lineSpacing(6)
                    .textSelection(.enabled).padding(24)
            }
        } else { placeholder("Couldn't decode this TXT file (expected UTF-8).") }
    }

    private var unsupported: some View {
        placeholder(".\(book.fileExtension) is downloaded, but the reader handles PDF, EPUB and TXT for now.")
    }
    private func placeholder(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "book.closed").font(.largeTitle).foregroundStyle(theme.foreground.color.opacity(0.6))
            Text(message).font(FolioFont.ui(14)).foregroundStyle(theme.foreground.color).multilineTextAlignment(.center).padding()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Images

/// Decodes a cached EPUB image file. Empty view when the file is missing or undecodable.
private struct FileImage: View {
    let url: URL
    @State private var image: Image?
    var body: some View {
        Group {
            if let image {
                image.resizable().scaledToFit()
            }
        }
        .task {
            if let data = try? Data(contentsOf: url), let ui = UIImage(data: data) {
                image = Image(uiImage: ui)
            }
        }
    }
}

// MARK: - PDF

private struct PDFReaderView: UIViewRepresentable {
    let book: LibraryBook
    let fileURL: URL
    let onProgress: (Double) -> Void

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePage
        view.displayDirection = .vertical
        view.backgroundColor = .clear
        view.delegate = context.coordinator
        if let doc = PDFDocument(url: fileURL) {
            view.document = doc
            let startPage = Int(Double(max(doc.pageCount - 1, 0)) * min(max(book.progress, 0), 0.99))
            if startPage > 0, let page = doc.page(at: startPage) { view.go(to: page) }
        }
        context.coordinator.observe(view)
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onProgress: onProgress) }

    final class Coordinator: NSObject, PDFViewDelegate {
        let onProgress: (Double) -> Void
        private var observer: NSObjectProtocol?
        init(onProgress: @escaping (Double) -> Void) { self.onProgress = onProgress }
        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

        func observe(_ pdfView: PDFView) {
            observer = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged, object: pdfView, queue: .main
            ) { [weak self, weak pdfView] _ in
                guard let self, let pdfView,
                      let doc = pdfView.document, doc.pageCount > 1,
                      let current = pdfView.currentPage else { return }
                let index = doc.index(for: current)
                guard index != NSNotFound else { return }
                self.onProgress(Double(index) / Double(doc.pageCount - 1))
            }
        }
    }
}
