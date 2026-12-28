import Foundation
import ZIPFoundation

/// Minimal EPUB 2/3 reader: container.xml → OPF manifest/spine → XHTML chapters
/// reduced to plain text (block tags become paragraph breaks), plus a TOC from
/// the NCX file when present. No rendering engine — reflowed serif text, which
/// is what most users want on a phone anyway. Known limits (v1.1): no embedded
/// images, CSS ignored, EPUB 3 nav.xhtml TOCs fall back to chapter headings.
public struct EPUBDocument: Sendable {
    public struct Chapter: Sendable, Identifiable {
        public let id: Int
        public let title: String
        public let text: String
    }
    public struct TOCEntry: Sendable, Identifiable {
        public let id: Int // chapter id (spine index)
        public let title: String
    }
    public let title: String
    public let chapters: [Chapter]
    public let toc: [TOCEntry]
    public var bodyText: String { chapters.map(\.text).joined(separator: "\n\n") }
}

public enum EPUBError: LocalizedError {
    case notAZIP, noContainer, noOPF, empty
    public var errorDescription: String? {
        switch self {
        case .notAZIP: return "Not a valid EPUB (ZIP) file."
        case .noContainer: return "Missing META-INF/container.xml."
        case .noOPF: return "OPF package file not found."
        case .empty: return "EPUB contained no readable chapters."
        }
    }
}

public enum EPUBReader {
    public static func load(from url: URL) throws -> EPUBDocument {
        guard let archive = try? Archive(url: url, accessMode: .read) else { throw EPUBError.notAZIP }
        func entryData(_ path: String) -> Data? {
            archive.first { $0.path == path || $0.path.hasSuffix("/" + path) }
                .flatMap { try? Data(read: $0) }
        }
        guard let container = entryData("META-INF/container.xml"),
              let opfPath = String(decoding: container, as: UTF8.self)
                .regexFirst(#"full-path="([^"]+)""#) else { throw EPUBError.noContainer }
        guard let opfData = entryData(opfPath) else { throw EPUBError.noOPF }
        let opf = String(decoding: opfData, as: UTF8.self)
        let title = opf.regexFirst(#"<dc:title[^>]*>([^<]+)</dc:title>"#) ?? url.deletingPathExtension().lastPathComponent

        // manifest: id -> href
        var manifest: [String: String] = [:]
        let manifestRegex = try? NSRegularExpression(#"<item\s[^>]*>"#)
        for match in manifestRegex?.matches(in: opf, range: NSRange(opf.startIndex..., in: opf)) ?? [] {
            let item = String(opf[Range(match.range, in: opf)!])
            if let id = item.regexFirst(#"id="([^"]+)""#), let href = item.regexFirst(#"href="([^"]+)""#) {
                manifest[id] = href
            }
        }
        let spineRegex = try? NSRegularExpression(#"<itemref\s[^>]*idref="([^"]+)""#)
        let spine = (spineRegex?.matches(in: opf, range: NSRange(opf.startIndex..., in: opf)) ?? [])
            .compactMap { (opf as NSString).substring(with: $0.range(at: 1)) }
        let baseDir = (opfPath as NSString).deletingLastPathComponent
        var chapters: [EPUBDocument.Chapter] = []
        for (index, idref) in spine.enumerated() {
            guard let href = manifest[idref] else { continue }
            let path = baseDir.isEmpty ? href : "\(baseDir)/\(href)"
                .replacingOccurrences(of: "../", with: "")
            guard let data = entryData(path.removingPercentEncoding ?? path) else { continue }
            let text = htmlToText(String(decoding: data, as: UTF8.self))
            guard !text.isEmpty else { continue }
            let heading = text.components(separatedBy: "\n").first { !$0.isEmpty } ?? "Chapter \(index + 1)"
            chapters.append(.init(id: index, title: String(heading.prefix(80)), text: text))
        }
        guard !chapters.isEmpty else { throw EPUBError.empty }
        let chapterIDs = Set(chapters.map(\.id))
        let toc = Self.parseNCX(opf: opf, manifest: manifest, spine: spine, baseDir: baseDir, entryData: entryData)
            .filter { chapterIDs.contains($0.id) }
        return EPUBDocument(title: title, chapters: chapters,
                            toc: toc.isEmpty ? chapters.map { .init(id: $0.id, title: $0.title) } : toc)
    }

    /// NCX <navPoint> → (label, content src) mapped back to a spine index via href.
    static func parseNCX(opf: String, manifest: [String: String], spine: [String],
                         baseDir: String, entryData: (String) -> Data?) -> [EPUBDocument.TOCEntry] {
        guard let ncxHref = manifest.values.first(where: { $0.lowercased().hasSuffix(".ncx") }),
              let data = entryData(baseDir.isEmpty ? ncxHref : "\(baseDir)/\(ncxHref)") else { return [] }
        let ncx = String(decoding: data, as: UTF8.self)
        let hrefToIndex: [String: Int] = Dictionary(spine.enumerated().compactMap { i, idref in
            manifest[idref].map { ($0.removingPercentEncoding ?? $0, i) }
        }, uniquingKeysWith: { first, _ in first })
        let pointRegex = try? NSRegularExpression(#"<navPoint[\s\S]*?</navPoint>"#)
        var entries: [EPUBDocument.TOCEntry] = []
        for match in pointRegex?.matches(in: ncx, range: NSRange(ncx.startIndex..., in: ncx)) ?? [] {
            let point = String(ncx[Range(match.range, in: ncx)!])
            guard let label = point.regexFirst(#"<text>([^<]+)</text>"#),
                  let src = point.regexFirst(#"<content[^>]*src="([^"]+)""#) else { continue }
            let file = src.components(separatedBy: "#").first?.removingPercentEncoding ?? src
            guard let index = hrefToIndex[file] else { continue }
            entries.append(.init(id: index, title: label.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return entries
    }

    static func htmlToText(_ html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: #"(?is)<(script|style)[^>]*>.*?</\1>"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?i)</(p|h[1-6]|li|div|section|article|br)[^>]*>"#, with: "\n\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?i)<br[^>]*>"#, with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        for (entity, char) in ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " "] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        return s.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}
