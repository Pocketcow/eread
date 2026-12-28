import Foundation

/// MOBI (PalmDOC) reader: PalmDB record table → record 0 headers → LZ77
/// decompression → HTML payload rendered as reflowed serif text.
/// Limits: compression type 1 only (uncompressed type 0 also handled); no
/// encryption, no embedded fonts/images, no TOC — v1 like the EPUB path.
public struct MOBIDocument: Sendable {
    public let title: String
    public let text: String
}

public enum MOBIError: LocalizedError {
    case notMOBI, noRecords, unsupportedCompression(UInt16)
    public var errorDescription: String? {
        switch self {
        case .notMOBI: return "Not a MOBI/PalmDOC file."
        case .noRecords: return "MOBI file has no data records."
        case .unsupportedCompression(let c): return "Unsupported MOBI compression type \(c)."
        }
    }
}

public enum MOBIReader {
    public static func load(from url: URL) throws -> MOBIDocument {
        let data = try Data(contentsOf: url)
        guard data.count > 78 else { throw MOBIError.notMOBI }
        let recordCount = Int(data.beUInt16(at: 76))
        guard recordCount > 0, 78 + recordCount * 8 <= data.count else { throw MOBIError.noRecords }
        var records: [Data] = []
        for i in 0..<recordCount {
            let offset = Int(data.beUInt32(at: 78 + i * 8))
            let next = i + 1 < recordCount ? Int(data.beUInt32(at: 78 + (i + 1) * 8)) : data.count
            guard offset >= 0, next > offset, next <= data.count else { continue }
            records.append(data.subdata(in: offset..<next))
        }
        guard let first = records.first, first.count >= 16 else { throw MOBIError.notMOBI }
        let compression = first.beUInt16(at: 0)
        guard compression <= 1 else { throw MOBIError.unsupportedCompression(compression) }
        _ = first.beUInt32(at: 4) // uncompressed size — advisory only; decode is length-checked by the loop
        // Data payload: record 0 from the MOBI header end, then records 1…n verbatim.
        var payload = Data()
        if let start = mobiDataStart(in: first) { payload.append(first.subdata(in: start..<first.count)) }
        for record in records.dropFirst() { payload.append(record) }
        let decoded: Data
        if compression == 0 {
            decoded = payload
        } else {
            decoded = decompress(payload) ?? payload
        }
        let html = String(decoding: decoded, as: UTF8.self)
        let title = html.regexFirst(#"<title[^>]*>([^<]+)</title>"#) ?? url.deletingPathExtension().lastPathComponent
        return MOBIDocument(title: title, text: EPUBReader.htmlToText(html))
    }

    /// Offset in record 0 where the HTML payload starts: 16-byte PalmDOC header
    /// + MOBI header (length at MOBI+4). Falls back to 16+232 (standard length).
    static func mobiDataStart(in record0: Data) -> Int? {
        guard let range = record0.range(of: Data("MOBI".utf8), options: [], in: 16..<min(record0.count, 512)),
              range.upperBound + 8 <= record0.count else { return nil }
        let headerLength = Int(record0.beUInt32(at: range.lowerBound + 4))
        let start = range.lowerBound + headerLength
        return start < record0.count ? start : nil
    }

    /// PalmDOC LZ77: <128 literal run, 128 newline, 129 space,
    /// 130–237 space+char, 238–255 word-list (v1: emit a space).
    public static func decompress(_ data: Data) -> Data? {
        var out = Data(); out.reserveCapacity(data.count * 2)
        var i = data.startIndex
        while i < data.endIndex {
            let b = data[i]; i = data.index(after: i)
            if b < 128 {
                let count = Int(b) + 1
                guard data.endIndex - i >= count else { return nil }
                out.append(data[i..<data.index(i, offsetBy: count)]); i = data.index(i, offsetBy: count)
            } else if b == 128 {
                out.append(10)
            } else if b == 129 {
                out.append(32)
            } else if b <= 237 {
                guard i < data.endIndex else { return nil }
                out.append(32); out.append(data[i]); i = data.index(after: i)
            } else {
                out.append(32) // 238–255: word-list — v1 emits a space
            }
        }
        return out
    }
}

extension Data {
    func beUInt16(at offset: Int) -> UInt16 {
        guard offset + 2 <= count else { return 0 }
        return (UInt16(self[offset]) << 8) | UInt16(self[offset + 1])
    }
    func beUInt32(at offset: Int) -> UInt32 {
        guard offset + 4 <= count else { return 0 }
        return (UInt32(self[offset]) << 24) | (UInt32(self[offset + 1]) << 16)
            | (UInt32(self[offset + 2]) << 8) | UInt32(self[offset + 3])
    }
    func range(of needle: Data, options: Data.SearchOptions = [], in range: Range<Int>) -> Range<Int>? {
        let sub = subdata(in: range.lowerBound..<Swift.min(range.upperBound, count))
        guard let found = sub.range(of: needle, options: options) else { return nil }
        return (found.lowerBound + range.lowerBound)..<(found.upperBound + range.lowerBound)
    }
}
