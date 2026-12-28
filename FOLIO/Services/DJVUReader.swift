import Foundation
#if canImport(Compression)
import Compression
#endif

/// DJVU text-layer reader. Walks DJVU chunks, inflates TXTz chunks, and parses
/// the TXT zone tree (page → paragraph → line → word) into plain text.
/// Scanned pages with no text layer render nothing here — IW44/JBIG2 image
/// decoding is a later pass; most LibGen DJVUs do carry a hidden text layer.
public struct DJVUDocument: Sendable {
    public let title: String
    public let text: String
}

public enum DJVUError: LocalizedError {
    case notDJVU, noTextLayer
    public var errorDescription: String? {
        switch self {
        case .notDJVU: return "Not a DJVU file."
        case .noTextLayer: return "This DJVU has no text layer — scanned images only."
        }
    }
}

public enum DJVUReader {
    public static func load(from url: URL) throws -> DJVUDocument {
        let data = try Data(contentsOf: url)
        guard data.count >= 8, data.subdata(in: 0..<4) == Data("DJVU".utf8) else { throw DJVUError.notDJVU }
        var pages: [String] = []
        var i = 0
        while i + 8 <= data.count {
            let id = String(decoding: data[i..<i + 4], as: UTF8.self)
            let length = Int(data.beUInt32(at: i + 4))
            let start = i + 8
            guard length >= 0, start + length <= data.count else { break }
            if id == "TXTz" || id == "TXT " {
                let raw = data.subdata(in: start..<start + length)
                if let text = parseTxtChunk(id == "TXTz" ? (zlibDecompress(raw) ?? raw) : raw), !text.isEmpty {
                    pages.append(text)
                }
            }
            i = start + length + (length % 2) // chunks are word-aligned
        }
        guard !pages.isEmpty else { throw DJVUError.noTextLayer }
        return DJVUDocument(title: url.deletingPathExtension().lastPathComponent,
                            text: pages.joined(separator: "\n\n"))
    }

    /// Parse one TXT chunk: 1 version + 1 flags + 4 width + 4 height, then a
    /// single page zone. Words are joined with spaces, lines with newlines.
    static func parseTxtChunk(_ data: Data) -> String? {
        guard data.count >= 10 else { return nil }
        var pos = 10
        var out: [String] = []
        parseZone(data, &pos, into: &out)
        return out.isEmpty ? nil : out.joined(separator: " ")
    }

    /// Page zone: coords (16 BE) + object count (1 byte), then that many objects.
    static func parseZone(_ data: Data, _ pos: inout Int, into out: inout [String]) {
        guard pos + 17 <= data.count else { return }
        pos += 16 // coords
        let count = Int(data[pos]); pos += 1
        for _ in 0..<count { parseObject(data, &pos, into: &out) }
    }

    /// Object: type (1 byte), coords (16 BE), subobject count (1 byte), then
    /// subobjects — or, for a word (type 3), a null-terminated text string.
    static func parseObject(_ data: Data, _ pos: inout Int, into out: inout [String]) {
        guard pos + 18 <= data.count else { return }
        let type = data[pos]; pos += 1
        pos += 16 // coords
        let subCount = Int(data[pos]); pos += 1
        if type == 3 { // word
            let start = pos
            while pos < data.count, data[pos] != 0 { pos += 1 }
            if pos > start { out.append(String(decoding: data[start..<pos], as: UTF8.self)) }
            pos += 1 // terminator
        } else {
            for _ in 0..<subCount { parseObject(data, &pos, into: &out) }
        }
    }

    #if canImport(Compression)
    static func zlibDecompress(_ data: Data) -> Data? {
        var out = Data(count: max(data.count * 4, 4096))
        let written = out.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, out.count,
                                          src.bindMemory(to: UInt8.self).baseAddress!, data.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        out.count = written
        return out
    }
    #else
    static func zlibDecompress(_ data: Data) -> Data? { nil }
    #endif
}
