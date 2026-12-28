import Foundation

/// A result from a LibGen mirror. Identity is the file MD5 — stable across mirrors.
public struct RemoteBook: Identifiable, Hashable, Codable, Sendable {
    public let id: String            // MD5 (32 hex chars)
    public var md5: String { id }
    public var title: String
    public var author: String
    public var publisher: String
    public var year: Int?
    public var pages: Int?
    public var language: String
    public var fileExtension: String // "pdf" | "epub" | "txt" | "djvu" | "mobi" | ...
    public var fileSizeBytes: Int64?
    public var recordID: String?     // numeric LibGen record id, when known

    public init(id: String, title: String, author: String = "", publisher: String = "",
                year: Int? = nil, pages: Int? = nil, language: String = "",
                fileExtension: String = "", fileSizeBytes: Int64? = nil, recordID: String? = nil) {
        self.id = id; self.title = title; self.author = author; self.publisher = publisher
        self.year = year; self.pages = pages; self.language = language
        self.fileExtension = fileExtension.lowercased()
        self.fileSizeBytes = fileSizeBytes; self.recordID = recordID
    }

    public var displayAuthor: String { author.isEmpty ? "Unknown author" : author }
    public var displaySize: String {
        guard let b = fileSizeBytes, b > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }
    public var detailURL: URL? { URL(string: "https://libgen.li/ads.php?md5=\(id)") }
    /// Best-effort cover. LibGen serves JPGs under /covers/<first-letter>/<md5>.jpg on some mirrors;
    /// the UI falls back to a generated typographic cover when this 404s.
    public var coverURL: URL? {
        guard let first = id.first else { return nil }
        return URL(string: "https://libgen.li/covers/\(first)/\(id).jpg")
    }
    public var isReadableInApp: Bool {
        ["pdf", "epub", "txt", "mobi", "djvu"].contains(fileExtension)
    }
}

/// A downloaded book in the local library.
public struct LibraryBook: Identifiable, Hashable, Codable, Sendable {
    public let id: String // MD5
    public var title: String
    public var author: String
    public var fileExtension: String
    public var language: String
    public var fileSizeBytes: Int64
    public var localFileName: String // e.g. "<md5>.pdf" inside Documents/Library/
    public var downloadedAt: Date
    public var lastOpenedAt: Date?
    public var progress: Double // 0...1
    public var isFavorite: Bool

    public init(id: String, title: String, author: String, fileExtension: String,
                language: String, fileSizeBytes: Int64, localFileName: String,
                downloadedAt: Date = Date(), lastOpenedAt: Date? = nil,
                progress: Double = 0, isFavorite: Bool = false) {
        self.id = id; self.title = title; self.author = author
        self.fileExtension = fileExtension.lowercased(); self.language = language
        self.fileSizeBytes = fileSizeBytes; self.localFileName = localFileName
        self.downloadedAt = downloadedAt; self.lastOpenedAt = lastOpenedAt
        self.progress = progress; self.isFavorite = isFavorite
    }

    public var displaySize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
    public var percentRead: Int { Int((progress * 100).rounded()) }
    public func fileURL(in directory: URL) -> URL { directory.appendingPathComponent(localFileName) }
}

public enum ReaderTheme: String, CaseIterable, Codable, Sendable {
    case paper, sepia, ink
    public var label: String { switch self {
        case .paper: return "Paper"
        case .sepia: return "Sepia"
        case .ink:   return "Ink (dark)"
    }}
    public var background: ColorToken { switch self {
        case .paper: return .paperBG
        case .sepia: return .sepiaBG
        case .ink:   return .inkBG
    }}
    public var foreground: ColorToken { switch self {
        case .paper: return .inkText
        case .sepia: return .sepiaText
        case .ink:   return .paperText
    }}
}

/// Raw hex tokens kept platform-free so Theme.swift can map them to SwiftUI Color.
public enum ColorToken: String, Sendable {
    case inkBG = "#0B0B10", paperBG = "#F7F3EC", sepiaBG = "#F1E6CF"
    case inkText = "#EDEDEA", paperText = "#F5F1E8", sepiaText = "#3B2F23"
    case accent = "#D9A441", muted = "#8E8E96"
}
