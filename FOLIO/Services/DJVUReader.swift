import Foundation
#if canImport(Compression)
import Compression
#endif

/// DJVU text-layer reader. Walks DJVU chunks, inflates TXTz chunks, and parses
/// the TXT zone tree (page → line → word) into plain text. Scanned pages with
/// no text layer render nothing here — IW44/JBIG2 image decoding is a later pass.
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
        var i = 4 // skip the "DJVU" magic; chunks follow
        while i + 8 <= data.count {
            let id = String(decoding: data[i..<i + 4], as: UTF8.self)
            let length = Int(data.beUInt32(at: i + 4))
            let start = i + 8
            guard length >= 0, start + length <= data.count else { break }
            if id == "TXTz" || id == "TXT " {
                let raw = data.subdata(in: start..<start + length)
                if let text = parseTxtChunk(id == "TXTz" ? (inflate(raw) ?? zlibDecompress(raw) ?? raw) : raw), !text.isEmpty {
                    pages.append(text)
                }
            }
            i = start + length + (length % 2) // chunks are word-aligned
        }
        guard !pages.isEmpty else { throw DJVUError.noTextLayer }
        return DJVUDocument(title: url.deletingPathExtension().lastPathComponent,
                            text: pages.joined(separator: "\n\n"))
    }

    /// Parse one TXT chunk: 1 version + 1 flags + 4 width + 4 height, then a page zone.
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
        pos += 16
        let count = Int(data[pos]); pos += 1
        for _ in 0..<count { parseObject(data, &pos, into: &out) }
    }

    /// Object: type (1 byte), coords (16 BE), subobject count (1 byte), then
    /// subobjects — or, for a word (type 3), a null-terminated text string.
    static func parseObject(_ data: Data, _ pos: inout Int, into out: inout [String]) {
        guard pos + 18 <= data.count else { return }
        let type = data[pos]; pos += 1
        pos += 16
        let subCount = Int(data[pos]); pos += 1
        if type == 3 {
            let start = pos
            while pos < data.count, data[pos] != 0 { pos += 1 }
            if pos > start { out.append(String(decoding: data[start..<pos], as: UTF8.self)) }
            pos += 1
        } else {
            for _ in 0..<subCount { parseObject(data, &pos, into: &out) }
        }
    }

    // MARK: - Pure-Swift inflate (zlib wrapper)

    static func inflate(_ data: Data) -> Data? {
        guard data.count >= 2, data[data.startIndex] & 0x0F == 8 else { return nil }
        var bitPos = 16 // skip zlib header
        var out = Data()
        func readBit() -> Int? {
            let byteIndex = data.startIndex + bitPos / 8
            guard byteIndex < data.endIndex else { return nil }
            let bit = Int((data[byteIndex] >> (bitPos % 8)) & 1)
            bitPos += 1
            return bit
        }
        func readBits(_ count: Int) -> Int? {
            var value = 0
            for i in 0..<count { guard let b = readBit() else { return nil }; value |= b << i }
            return value
        }
        // Canonical Huffman table: (code, length) -> symbol.
        func makeTable(_ lengths: [Int]) -> [(code: Int, length: Int, symbol: Int)] {
            var table: [(code: Int, length: Int, symbol: Int)] = []
            var code = 0
            for length in 1...15 {
                for symbol in lengths.indices where lengths[symbol] == length {
                    table.append((code, length, symbol))
                    code += 1
                }
                code <<= 1
            }
            return table
        }
        func decode(_ table: [(code: Int, length: Int, symbol: Int)]) -> Int? {
            var code = 0
            for length in 1...15 {
                guard let bit = readBit() else { return nil }
                code = (code << 1) | bit
                if let hit = table.first(where: { $0.code == code && $0.length == length }) { return hit.symbol }
            }
            return nil
        }
        let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
        let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
        let distanceBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
        let distanceExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
        var finalBlock = false
        while !finalBlock {
            guard let bfinal = readBit(), let btype = readBits(2) else { return nil }
            finalBlock = bfinal == 1
            switch btype {
            case 0:
                bitPos = (bitPos + 7) & ~7
                guard let length = readBits(16), let nlen = readBits(16), length == nlen ^ 0xFFFF else { return nil }
                let start = data.startIndex + bitPos / 8
                guard start + length <= data.endIndex else { return nil }
                out.append(data[start..<start + length]); bitPos += length * 8
            case 1, 2:
                var litLengths = [Int](repeating: 0, count: 288)
                var distLengths = [Int](repeating: 0, count: 32)
                if btype == 2 {
                    guard let hlit = readBits(5), let hdist = readBits(5), let hclen = readBits(4) else { return nil }
                    let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
                    var clLengths = [Int](repeating: 0, count: 19)
                    for i in 0..<(hclen + 4) { guard let l = readBits(3) else { return nil }; clLengths[order[i]] = l }
                    let clTable = makeTable(clLengths)
                    var all = [Int](repeating: 0, count: hlit + 257 + hdist + 32)
                    var idx = 0
                    while idx < all.count {
                        guard let symbol = decode(clTable) else { return nil }
                        switch symbol {
                        case 0...15: all[idx] = symbol; idx += 1
                        case 16:
                            guard let r = readBits(2), idx > 0 else { return nil }
                            for _ in 0..<(r + 3) { guard idx < all.count else { return nil }; all[idx] = all[idx - 1]; idx += 1 }
                        case 17:
                            guard let r = readBits(3) else { return nil }
                            for _ in 0..<(r + 3) { guard idx < all.count else { return nil }; all[idx] = 0; idx += 1 }
                        case 18:
                            guard let r = readBits(7) else { return nil }
                            for _ in 0..<(r + 11) { guard idx < all.count else { return nil }; all[idx] = 0; idx += 1 }
                        default: return nil
                        }
                    }
                    litLengths = Array(all.prefix(hlit + 257))
                    distLengths = Array(all.dropFirst(hlit + 257).prefix(hdist + 32))
                } else {
                    for i in 0..<144 { litLengths[i] = 8 }
                    for i in 144..<256 { litLengths[i] = 9 }
                    for i in 256..<280 { litLengths[i] = 7 }
                    for i in 280..<288 { litLengths[i] = 8 }
                    for i in 0..<32 { distLengths[i] = 5 }
                }
                let litTable = makeTable(litLengths)
                let distTable = makeTable(distLengths)
                while true {
                    guard let symbol = decode(litTable) else { return nil }
                    if symbol < 256 { out.append(UInt8(symbol)) }
                    else if symbol == 256 { break }
                    else {
                        let code = symbol - 257
                        guard code < lengthBase.count else { return nil }
                        var length = lengthBase[code]
                        if lengthExtra[code] > 0 { guard let e = readBits(lengthExtra[code]) else { return nil }; length += e }
                        guard let distSymbol = decode(distTable), distSymbol < distanceBase.count else { return nil }
                        var distance = distanceBase[distSymbol]
                        if distanceExtra[distSymbol] > 0 { guard let e = readBits(distanceExtra[distSymbol]) else { return nil }; distance += e }
                        guard distance <= out.count else { return nil }
                        for _ in 0..<length { out.append(out[out.count - distance]) }
                    }
                }
            default: return nil
            }
        }
        return out
    }

    #if canImport(Compression)
    static func zlibDecompress(_ data: Data) -> Data? {
        let dstCapacity = max(data.count * 4, 4096)
        var out = Data(count: dstCapacity)
        let written = out.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, dstCapacity,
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
