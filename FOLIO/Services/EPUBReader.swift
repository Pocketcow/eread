import Foundation
import ZIPFoundation

/// Minimal EPUB 2/3 reader: container.xml → OPF manifest/spine → XHTML chapters
/// reduced to plain text (block tags become paragraph breaks), plus a TOC from
/// the NCX file when present. No rendering engine — reflowed serif text, which
/// is what most users want on a phone anyway. Known limits (v1.2): CSS ignored,
/// EPUB 3 nav.xhtml TOCs fall back to chapter headings.
public struct EPUBDocument: Sendable {
    public struct Chapter: Sendable, Identifiable {
        public enum Segment: Sendable {
            case text(String)
            case image(URL)
        }
        public let id: Int
        public let title: String
        public let text: String // all text segments joined, for search/preview
        public let segments: [Segment] // document order: text and images interleaved
        public var imageFiles: [URL] { segments.compactMap { if case .image(let url) = $0 { return url }; return nil } }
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
    public static func load(from url: URL, imageCache: URL) throws -> EPUBDocument {
        try FileManager.default.createDirectory(at: imageCache, withIntermediateDirectories: true)
        guard let archive = try? Archive(url: url, accessMode: .read) else { throw EPUBError.notAZIP }
        func entryData(_ path: String) -> Data? {
            guard let entry = archive.first(where: { $0.path == path || $0.path.hasSuffix("/" + path) }) else { return nil }
            var data = Data()
            do { try archive.extract(entry) { data.append($0) } } catch { return nil }
            return data
        }
        guard let container = entryData("META-INF/container.xml"),
              let opfPath = String(decoding: container, as: UTF8.self)
                .regexFirst(#"full-path="([^"]+)""#) else { throw EPUBError.noContainer }
        guard let opfData = entryData(opfPath) else { throw EPUBError.noOPF }
        let opf = String(decoding: opfData, as: UTF8.self)
        let title = opf.regexFirst(#"<dc:title[^>]*>([^<]+)</dc:title>"#) ?? url.deletingPathExtension().lastPathComponent

        // manifest: id -> href
        var manifest: [String: String] = [:]
        let manifestRegex = try? NSRegularExpression(pattern: #"<item\s[^>]*>"#)
        for match in manifestRegex?.matches(in: opf, range: NSRange(opf.startIndex..., in: opf)) ?? [] {
            let item = String(opf[Range(match.range, in: opf)!])
            if let id = item.regexFirst(#"id="([^"]+)""#), let href = item.regexFirst(#"href="([^"]+)""#) {
                manifest[id] = href
            }
        }
        let spineRegex = try? NSRegularExpression(pattern: #"<itemref\s[^>]*idref="([^"]+)""#)
        let spine = (spineRegex?.matches(in: opf, range: NSRange(opf.startIndex..., in: opf)) ?? [])
            .compactMap { (opf as NSString).substring(with: $0.range(at: 1)) }
        let baseDir = (opfPath as NSString).deletingLastPathComponent
        var chapters: [EPUBDocument.Chapter] = []
        for (index, idref) in spine.enumerated() {
            guard let href = manifest[idref] else { continue }
            let path = baseDir.isEmpty ? href : "\(baseDir)/\(href)"
                .replacingOccurrences(of: "../", with: "")
            guard let data = entryData(path.removingPercentEncoding ?? path) else { continue }
            let html = String(decoding: data, as: UTF8.self)
            let parsed = segmentHTML(html, chapterPath: path, entryData: entryData, cache: imageCache, chapterIndex: index)
            guard !parsed.text.isEmpty else { continue }
            let heading = parsed.text.components(separatedBy: "\n").first { !$0.isEmpty } ?? "Chapter \(index + 1)"
            chapters.append(.init(id: index, title: String(heading.prefix(80)), text: parsed.text, segments: parsed.segments))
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
        let pointRegex = try? NSRegularExpression(pattern: #"<navPoint[\s\S]*?</navPoint>"#)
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

    static func imageSources(in html: String) -> [String] {
        let regex = try? NSRegularExpression(pattern: #"<img[^>]*\ssrc="([^"]+)""#, options: [.caseInsensitive])
        return (regex?.matches(in: html, range: NSRange(html.startIndex..., in: html)) ?? [])
            .compactMap { (html as NSString).substring(with: $0.range(at: 1)) }
            .filter { !$0.lowercased().hasPrefix("data:") }
    }

    /// Decode one <img> into `cache` (dedupe by src within the chapter via `seen`).
    static func resolveImage(_ src: String, chapterPath: String, entryData: (String) -> Data?,
                             cache: URL, chapterIndex: Int, ordinal: Int, seen: inout Set<String>) -> URL? {
        let clean = src.components(separatedBy: "#").first?.removingPercentEncoding ?? src
        guard !clean.isEmpty, seen.insert(clean).inserted else { return nil }
        let chapterDir = (chapterPath as NSString).deletingLastPathComponent
        let resolved = chapterDir.isEmpty ? clean : normalizePath("\(chapterDir)/\(clean)")
        guard let data = entryData(resolved), !data.isEmpty else { return nil }
        let ext = URL(fileURLWithPath: clean).pathExtension.isEmpty ? "jpg" : URL(fileURLWithPath: clean).pathExtension
        let dest = cache.appendingPathComponent("ch\(chapterIndex)-\(ordinal).\(ext)")
        if !FileManager.default.fileExists(atPath: dest.path) { try? data.write(to: dest, options: .atomic) }
        return dest
    }

    /// Split chapter HTML at <img> tags: text runs become .text segments (via
    /// htmlToText), resolvable images become .image segments, in document order.
    static func segmentHTML(_ html: String, chapterPath: String, entryData: (String) -> Data?,
                            cache: URL, chapterIndex: Int) -> (text: String, segments: [EPUBDocument.Chapter.Segment]) {
        let regex = try? NSRegularExpression(pattern: #"<img[^>]*\ssrc="([^"]+)"[^>]*/?>"#, options: [.caseInsensitive])
        let ns = html as NSString
        guard let regex else { return ("", []) }
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var segments: [EPUBDocument.Chapter.Segment] = []
        var seen: Set<String> = []
        var cursor = 0
        for (ordinal, match) in matches.enumerated() {
            let before = htmlToText(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            if !before.isEmpty { segments.append(.text(before)) }
            let src = ns.substring(with: match.range(at: 1))
            if let url = resolveImage(src, chapterPath: chapterPath, entryData: entryData, cache: cache, chapterIndex: chapterIndex, ordinal: ordinal, seen: &seen) {
                segments.append(.image(url))
            }
            cursor = match.range.upperBound
        }
        let tail = htmlToText(ns.substring(from: cursor))
        if !tail.isEmpty { segments.append(.text(tail)) }
        let text = segments.compactMap { if case .text(let t) = $0 { return t }; return nil }
            .joined(separator: "\n\n")
        return (text, segments)
    }

    static func normalizePath(_ path: String) -> String {
        var parts: [String] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            if part == ".." { _ = parts.popLast() }
            else if part != "." { parts.append(String(part)) }
        }
        return parts.joined(separator: "/")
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
