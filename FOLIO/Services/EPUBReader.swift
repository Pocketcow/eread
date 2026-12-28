import Foundation
import ZIPFoundation

/// Minimal EPUB 2/3 reader: container.xml → OPF manifest/spine → XHTML chapters
/// reduced to plain text (block tags become paragraph breaks). No rendering engine —
/// reflowed serif text, which is what most users want on a phone anyway.
/// Known limits (v1): no embedded images, no TOC navigation, CSS ignored.
public struct EPUBDocument: Sendable {
    public struct Chapter: Sendable, Identifiable {
        public let id: Int
        public let title: String
        public let text: String
    }
    public let title: String
    public let chapters: [Chapter]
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
        return EPUBDocument(title: title, chapters: chapters)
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
