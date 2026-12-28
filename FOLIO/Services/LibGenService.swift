import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Talks to LibGen mirrors. Verified end-to-end against libgen.li on 2026-12-28:
/// - Free-text search is HTML:  GET /index.php?req=<query>&columns[]=t&columns[]=a&columns[]=i
///   → <table id="tablelibgen">. Without columns[] the server returns the search
///   form itself; json.php does NOT do free-text ({"error":"No Request keys"}).
/// - Detail by md5:             GET /json.php?md5=<md5>&fields=…&object=f
///   → JSON keyed by record id, file fields only (md5/filesize/extension) — title
///   and author come from the search row.
/// - Download key:            GET /ads.php?md5=<md5>  → get.php?md5=…&key=<KEY> link
/// - File:                    GET /get.php?md5=<md5>&key=<key>  → 206, octet-stream
///   (verified: EPUB returns PK zip header; bare get.php 307s to the ads page)
public struct LibGenService: Sendable {
    public static let defaultMirrors = [
        "https://libgen.li", "https://libgen.is", "https://libgen.rs", "https://libgen.st",
    ]
    public var mirrors: [String]
    public var session: URLSession

    public init(mirrors: [String] = LibGenService.defaultMirrors, session: URLSession = .shared) {
        self.mirrors = mirrors.filter { !$0.isEmpty }
        self.session = session
    }

    // MARK: Search

    public func search(query: String, fileExtension: String? = nil, language: String? = nil,
                       limit: Int = 60) async throws -> [RemoteBook] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var lastError: Error = URLError(.cannotLoadResource)
        for base in mirrors {
            do {
                var comps = URLComponents(string: "\(base)/index.php")!
                comps.queryItems = [URLQueryItem(name: "req", value: q)]
                // columns[] is required: without it the server returns the form, not results.
                for column in ["t", "a", "i"] {
                    comps.queryItems?.append(URLQueryItem(name: "columns[]", value: column))
                }
                let (data, _) = try await session.data(from: comps.url!)
                var books = Self.parseSearchHTML(String(decoding: data, as: UTF8.self))
                if let ext = fileExtension, !ext.isEmpty {
                    books = books.filter { $0.fileExtension == ext.lowercased() }
                }
                if let lang = language, !lang.isEmpty {
                    books = books.filter { $0.language.localizedCaseInsensitiveContains(lang) }
                }
                if !books.isEmpty { return Array(books.prefix(limit)) }
            } catch { lastError = error }
        }
        throw lastError
    }

    /// Parse the #tablelibgen results table. Column order varies by mirror, so this is
    /// heuristic on purpose: md5 + title come from the row's links, year/pages/language/size
    /// are recognised by shape, extension from a known-extension cell or the link text.
    public static func parseSearchHTML(_ html: String) -> [RemoteBook] {
        guard let start = html.range(of: "id=\"tablelibgen\"") ?? html.range(of: "id='tablelibgen'") else { return [] }
        let tail = html[start.lowerBound...]
        guard let end = tail.range(of: "</table>") else { return [] }
        let table = String(tail[..<end.lowerBound])
        let knownExts: Set<String> = ["pdf", "epub", "mobi", "azw3", "azw", "djvu", "txt",
                                      "cbz", "cbr", "fb2", "doc", "docx", "rtf", "chm", "kfx"]
        let knownLangs: Set<String> = ["english", "russian", "german", "french", "spanish",
                                       "italian", "portuguese", "chinese", "japanese", "polish",
                                       "dutch", "swedish", "finnish", "turkish", "ukrainian"]
        var books: [RemoteBook] = []
        for row in table.components(separatedBy: "<tr").dropFirst() {
            guard let md5 = row.regexFirst(#"md5=([a-fA-F0-9]{32})"#) else { continue }
            let cells = row.components(separatedBy: "<td").dropFirst()
                .map { $0.components(separatedBy: "</td>").first ?? "" }
                .map { stripTags($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard cells.count >= 2 else { continue }
            // Title = longest cell that is not a number/size; author = first cell when it differs.
            let titleCell = cells.max(by: { $0.count < $1.count }) ?? ""
            var author = cells.first ?? ""
            if author == titleCell || author.count > 120 { author = "" }
            var year: Int?, pages: Int?, lang = "", ext = "", size: Int64?
            for cell in cells {
                if let y = Int(cell), (1000...2099).contains(y) { year = y; continue }
                if cell.lowercased() == "english" || knownLangs.contains(cell.lowercased()) { lang = cell; continue }
                if knownExts.contains(cell.lowercased()) { ext = cell.lowercased(); continue }
                if let bytes = parseSize(cell) { size = bytes; continue }
                if let n = Int(cell.replacingOccurrences(of: ",", with: "")), n > 10, n < 100_000, year == nil { pages = n }
            }
            books.append(RemoteBook(id: md5.lowercased(), title: titleCell, author: author,
                                    year: year, pages: pages, language: lang,
                                    fileExtension: ext, fileSizeBytes: size))
        }
        return books
    }

    // MARK: Detail (json.php)

    public func detail(md5: String) async throws -> RemoteBook? {
        let fields = "id,title,author,publisher,year,pages,language,extension,filesize,md5,coverurl"
        for base in mirrors {
            do {
                var comps = URLComponents(string: "\(base)/json.php")!
                comps.queryItems = [
                    URLQueryItem(name: "md5", value: md5),
                    URLQueryItem(name: "fields", value: fields),
                    URLQueryItem(name: "object", value: "f"),
                ]
                let (data, _) = try await session.data(from: comps.url!)
                if let book = Self.parseDetailJSON(data, fallbackMD5: md5) { return book }
            } catch { continue }
        }
        return nil
    }

    public static func parseDetailJSON(_ data: Data, fallbackMD5: String) -> RemoteBook? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]],
              let row = obj.values.first else { return nil }
        func str(_ k: String) -> String { (row[k] as? String) ?? "" }
        return RemoteBook(
            id: str("md5").isEmpty ? fallbackMD5 : str("md5").lowercased(),
            title: str("title"), author: str("author"), publisher: str("publisher"),
            year: Int(str("year")), pages: Int(str("pages")), language: str("language"),
            fileExtension: str("extension"), fileSizeBytes: Int64(str("filesize")),
            recordID: str("id").isEmpty ? nil : str("id"))
    }

    // MARK: Download

    /// Downloads to `destination` (overwrites atomically), reporting 0...1 progress.
    public func download(_ book: RemoteBook, to destination: URL,
                         progress: @escaping @Sendable (Double) -> Void) async throws {
        var lastError: Error = URLError(.cannotLoadResource)
        for base in mirrors {
            do {
                let key = try? await downloadKey(base: base, md5: book.id)
                var comps = URLComponents(string: "\(base)/get.php")!
                var items = [URLQueryItem(name: "md5", value: book.id)]
                if let key, !key.isEmpty { items.append(URLQueryItem(name: "key", value: key)) }
                comps.queryItems = items
                try await streamDownload(from: comps.url!, to: destination, progress: progress)
                return
            } catch { lastError = error }
        }
        throw lastError
    }

    func downloadKey(base: String, md5: String) async throws -> String? {
        var comps = URLComponents(string: "\(base)/ads.php")!
        comps.queryItems = [URLQueryItem(name: "md5", value: md5)]
        let (data, _) = try await session.data(from: comps.url!)
        let html = String(decoding: data, as: UTF8.self)
        return html.regexFirst(#"get\.php\?md5=[a-fA-F0-9]{32}&key=([^"&]+)"#)
            ?? html.regexFirst(#"name="key"\s+value="([^"]+)"#)
            ?? html.regexFirst(#"value="([^"]+)"\s+name="key"#)
    }

    func streamDownload(from url: URL, to destination: URL,
                        progress: @escaping @Sendable (Double) -> Void) async throws {
        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let expected = http.expectedContentLength > 0 ? http.expectedContentLength : -1
        var received: Int64 = 0
        let tmp = destination.appendingPathExtension("part-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: tmp.path, contents: nil)
        let handle = try FileHandle(forWritingTo: tmp)
        defer { try? handle.close() }
        var buffer = Data()
        buffer.reserveCapacity(65_536)
        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= 65_536 {
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if expected > 0 { progress(min(1, Double(received) / Double(expected))) }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            received += Int64(buffer.count)
            if expected > 0 { progress(min(1, Double(received) / Double(expected))) }
        }
        try? handle.close()
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: tmp, to: destination)
        progress(1)
    }

    // MARK: Helpers

    public static func parseSize(_ s: String) -> Int64? {
        let parts = s.trimmingCharacters(in: .whitespaces).split(separator: " ")
        guard let num = Double(parts.first ?? "") else { return nil }
        let unit = parts.count > 1 ? parts[1].lowercased() : "b"
        let mult: Double = (["b": 1.0, "kb": 1e3, "kib": 1024.0, "mb": 1e6, "mib": 1024.0 * 1024.0,
                            "gb": 1e9, "gib": 1024.0 * 1024.0 * 1024.0] as [String: Double])[unit] ?? 1.0
        return Int64(num * mult)
    }

    static func stripTags(_ s: String) -> String {
        var out = s.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        out = out.replacingOccurrences(of: "&amp;", with: "&")
                 .replacingOccurrences(of: "&nbsp;", with: " ")
                 .replacingOccurrences(of: "&#39;", with: "'")
                 .replacingOccurrences(of: "&quot;", with: "\"")
        return out.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }
}

