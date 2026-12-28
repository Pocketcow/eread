import Foundation

/// Metadata-only book from OpenLibrary. No file of its own — the detail view
/// bridges to LibGen by title (+ author) to find downloadable editions.
public struct OpenLibraryBook: Identifiable, Hashable, Codable, Sendable {
    public let id: String // "OL…M" edition key, or title+year fallback
    public var title: String
    public var authors: [String]
    public var firstPublishYear: Int?
    public var languages: [String] // ISO 639-2 codes, e.g. "eng"
    public var coverID: Int?

    public init(id: String, title: String, authors: [String] = [],
                firstPublishYear: Int? = nil, languages: [String] = [], coverID: Int? = nil) {
        self.id = id; self.title = title; self.authors = authors
        self.firstPublishYear = firstPublishYear; self.languages = languages; self.coverID = coverID
    }

    public var displayAuthors: String { authors.isEmpty ? "Unknown author" : authors.joined(separator: ", ") }
    public var coverURL: URL? {
        guard let coverID else { return nil }
        return URL(string: "https://covers.openlibrary.org/b/id/\(coverID)-M.jpg")
    }
    public var libgenQuery: String {
        authors.first.map { "\($0) \(title)" } ?? title
    }
}

/// Verified against openlibrary.org on 2026-12-28:
/// GET /search.json?q=<query>&limit=<n>&fields=title,author_name,first_publish_year,language,cover_i,edition_key
/// → {"num_found":…, "docs":[{title, author_name:[…], first_publish_year, language:[…], cover_i, edition_key:[…]}]}
public struct OpenLibraryService: Sendable {
    public var baseURL: URL
    public var session: URLSession

    public init(baseURL: URL = URL(string: "https://openlibrary.org")!, session: URLSession = .shared) {
        self.baseURL = baseURL; self.session = session
    }

    public func search(query: String, limit: Int = 30) async throws -> [OpenLibraryBook] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var comps = URLComponents(url: baseURL.appendingPathComponent("search.json"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "fields", value: "title,author_name,first_publish_year,language,cover_i,edition_key"),
        ]
        var request = URLRequest(url: comps.url!)
        request.setValue("FOLIO/0.1", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await session.data(for: request)
        return Self.parseResponse(data)
    }

    public static func parseResponse(_ data: Data) -> [OpenLibraryBook] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = root["docs"] as? [[String: Any]] else { return [] }
        return docs.compactMap { doc in
            guard let title = doc["title"] as? String, !title.isEmpty else { return nil }
            let edition = (doc["edition_key"] as? [String])?.first
            return OpenLibraryBook(
                id: edition ?? "\(title)-\(doc["first_publish_year"] as? Int ?? 0)",
                title: title,
                authors: doc["author_name"] as? [String] ?? [],
                firstPublishYear: doc["first_publish_year"] as? Int,
                languages: doc["language"] as? [String] ?? [],
                coverID: doc["cover_i"] as? Int)
        }
    }
}
