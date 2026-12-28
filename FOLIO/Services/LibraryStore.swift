import Foundation
import Observation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Local library: files in Documents/Library/, index as JSON in Application Support.
/// Deliberately no SwiftData — the index is one small file, easy to inspect and migrate.
@MainActor
@Observable
public final class LibraryStore {
    public var books: [LibraryBook] = []
    public var isLoading = false
    public var lastError: String?

    public let filesDirectory: URL
    private let indexURL: URL

    public init() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Library", isDirectory: true)
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Folio", isDirectory: true)
        try? fm.createDirectory(at: docs, withIntermediateDirectories: true)
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        filesDirectory = docs
        indexURL = support.appendingPathComponent("library.json")
        load()
    }

    // MARK: Queries

    public func book(id: String) -> LibraryBook? { books.first { $0.id == id } }
    public var continueReading: [LibraryBook] {
        books.filter { $0.progress > 0.01 && $0.progress < 0.99 }
             .sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
    }
    public var sortedLibrary: [LibraryBook] {
        books.sorted { ($0.lastOpenedAt ?? $0.downloadedAt) > ($1.lastOpenedAt ?? $1.downloadedAt) }
    }
    public var totalBytes: Int64 { books.reduce(0) { $0 + $1.fileSizeBytes } }

    // MARK: Mutations

    /// Save a downloaded file (already on disk) into the library index.
    @discardableResult
    public func registerDownload(_ book: RemoteBook, fileURL: URL) throws -> LibraryBook {
        let dest = filesDirectory.appendingPathComponent("\(book.id).\(book.fileExtension)")
        if fileURL != dest {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: fileURL, to: dest)
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int64) ?? book.fileSizeBytes ?? 0
        let entry = LibraryBook(id: book.id, title: book.title, author: book.author,
                                fileExtension: book.fileExtension, language: book.language,
                                fileSizeBytes: size, localFileName: dest.lastPathComponent)
        books.removeAll { $0.id == entry.id }
        books.append(entry); save()
        return entry
    }

    /// Import a PDF/EPUB/TXT from Files. MD5 is computed so re-imports dedupe.
    public func importFile(from source: URL) async throws -> LibraryBook {
        let ext = source.pathExtension.lowercased()
        guard ["pdf", "epub", "txt", "mobi", "djvu"].contains(ext) else {
            throw LibraryError.unsupportedExtension(ext)
        }
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: source)
        let md5 = data.md5Hex
        let dest = filesDirectory.appendingPathComponent("\(md5).\(ext)")
        if !FileManager.default.fileExists(atPath: dest.path) {
            try data.write(to: dest, options: .atomic)
        }
        let entry = LibraryBook(id: md5, title: source.deletingPathExtension().lastPathComponent,
                                author: "", fileExtension: ext, language: "",
                                fileSizeBytes: Int64(data.count), localFileName: dest.lastPathComponent)
        books.removeAll { $0.id == entry.id }
        books.append(entry); save()
        return entry
    }

    public func updateProgress(id: String, progress: Double) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        books[i].progress = min(1, max(0, progress))
        books[i].lastOpenedAt = Date()
        save()
    }
    public func markOpened(id: String) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        books[i].lastOpenedAt = Date(); save()
    }
    public func toggleFavorite(id: String) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        books[i].isFavorite.toggle(); save()
    }
    public func delete(id: String) {
        guard let entry = book(id: id) else { return }
        try? FileManager.default.removeItem(at: filesDirectory.appendingPathComponent(entry.localFileName))
        books.removeAll { $0.id == id }; save()
    }

    // MARK: Persistence

    func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([LibraryBook].self, from: data) else { return }
        books = decoded.filter { FileManager.default.fileExists(atPath: filesDirectory.appendingPathComponent($0.localFileName).path) }
    }
    func save() {
        guard let data = try? JSONEncoder().encode(books) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }
}

public enum LibraryError: LocalizedError {
    case unsupportedExtension(String)
    public var errorDescription: String? {
        switch self { case .unsupportedExtension(let e): return ".\(e) files can't be imported yet — PDF, EPUB and TXT are supported." }
    }
}

extension Data {
    var md5Hex: String {
        #if canImport(CryptoKit)
        return Insecure.MD5.hash(data: self).map { String(format: "%02x", $0) }.joined()
        #else
        return UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        #endif
    }
}
