import XCTest
@testable import FOLIO

final class LibGenParsingTests: XCTestCase {
    func testParseSearchHTML_extractsBooks() {
        let html = #"""
        <table id="tablelibgen"><tr><th>#</th><th>Author</th></tr>
        <tr><td>1</td><td><a href="book/index.php?md5=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa">Frank Herbert</a></td>
        <td><a href="ads.php?md5=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa">Dune</a></td>
        <td>Chilton</td><td>1965</td><td>412</td><td>English</td><td>12.3 MB</td><td>PDF</td></tr>
        <tr><td>2</td><td>William Gibson</td><td><a href="ads.php?md5=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb">Neuromancer</a></td>
        <td>1984</td><td>English</td><td>2.1 MB</td><td>EPUB</td></tr>
        </table>
        """#
        let books = LibGenService.parseSearchHTML(html)
        XCTAssertEqual(books.count, 2)
        XCTAssertEqual(books[0].title, "Dune")
        XCTAssertEqual(books[0].year, 1965)
        XCTAssertEqual(books[0].pages, 412)
        XCTAssertEqual(books[0].fileExtension, "pdf")
        XCTAssertEqual(books[0].fileSizeBytes, 12_300_000)
        XCTAssertEqual(books[1].fileExtension, "epub")
    }

    func testParseDetailJSON() throws {
        let json = #"{"abc123":{"id":"42","title":"Dune","author":"Frank Herbert","publisher":"Chilton","year":"1965","pages":"412","language":"English","extension":"pdf","filesize":"12345678","md5":"abc123"}}"#.data(using: .utf8)!
        let book = try XCTUnwrap(LibGenService.parseDetailJSON(json, fallbackMD5: "abc123"))
        XCTAssertEqual(book.title, "Dune")
        XCTAssertEqual(book.recordID, "42")
        XCTAssertEqual(book.fileSizeBytes, 12_345_678)
    }

    func testParseSize() {
        XCTAssertEqual(LibGenService.parseSize("12.3 MB"), 12_300_000)
        XCTAssertEqual(LibGenService.parseSize("512 KB"), 512_000)
        XCTAssertNil(LibGenService.parseSize("unknown"))
    }

    func testParseNCX() {
        let ncx = #"""
        <ncx><navMap>
        <navPoint id="n1"><navLabel><text>Chapter One</text></navLabel><content src="text/ch1.xhtml"/></navPoint>
        <navPoint id="n2"><navLabel><text>Chapter Two</text></navLabel><content src="text/ch2.xhtml#frag"/></navPoint>
        <navPoint id="n3"><navLabel><text>Missing</text></navLabel><content src="text/nope.xhtml"/></navPoint>
        </navMap></ncx>
        """#.data(using: .utf8)!
        let entries = EPUBReader.parseNCX(
            opf: "", manifest: ["c1": "text/ch1.xhtml", "c2": "text/ch2.xhtml", "ncx": "toc.ncx"],
            spine: ["c1", "c2"], baseDir: "OEBPS") { $0 == "OEBPS/toc.ncx" ? ncx : nil }
        XCTAssertEqual(entries.map(\.title), ["Chapter One", "Chapter Two"])
        XCTAssertEqual(entries.map(\.id), [0, 1])
    }

    func testOpenLibraryParse() {
        let json = #"{"num_found":2,"docs":[{"title":"Dune","author_name":["Frank Herbert"],"first_publish_year":1965,"language":["eng","fre"],"cover_i":11481354,"edition_key":["OL64020945M"]},{"author_name":["Nobody"]}]}"#.data(using: .utf8)!
        let books = OpenLibraryService.parseResponse(json)
        XCTAssertEqual(books.count, 1)
        XCTAssertEqual(books[0].title, "Dune")
        XCTAssertEqual(books[0].id, "OL64020945M")
        XCTAssertEqual(books[0].coverURL?.absoluteString, "https://covers.openlibrary.org/b/id/11481354-M.jpg")
        XCTAssertEqual(books[0].libgenQuery, "Frank Herbert Dune")
    }

    func testImageSourcesAndNormalize() {
        let html = #"<p><img src="../Images/cover.jpg" alt="cover"/><img src='x.png'/><img src="data:image/png;base64,AAA"/><img src="pic%20one.svg"></p>"#
        XCTAssertEqual(EPUBReader.imageSources(in: html), ["../Images/cover.jpg", "pic%20one.svg"])
        XCTAssertEqual(EPUBReader.normalizePath("OEBPS/Text/../../Images/a.jpg"), "Images/a.jpg")
        XCTAssertEqual(EPUBReader.normalizePath("OEBPS/Text/img.png"), "OEBPS/Text/img.png")
    }

    func testSegmentHTML_order() throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("folio-seg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cache) }
        let html = #"<p>Before.</p><img src="../Images/a.jpg"/><p>After.</p>"#
        let parsed = EPUBReader.segmentHTML(html, chapterPath: "OEBPS/Text/ch1.xhtml",
                                            entryData: { $0 == "OEBPS/Images/a.jpg" ? Data([1, 2, 3]) : nil },
                                            cache: cache, chapterIndex: 0)
        XCTAssertEqual(parsed.text, "Before.\n\nAfter.")
        XCTAssertEqual(parsed.segments.count, 3)
        guard case .text("Before.") = parsed.segments[0],
              case .image = parsed.segments[1],
              case .text("After.") = parsed.segments[2] else {
            return XCTFail("segments out of order: \(parsed.segments)")
        }
    }

    func testMOBIDecompress() {
        var encoded = Data([10]) // 11 literals
        encoded.append(contentsOf: Array("Hello world".utf8))
        encoded.append(128) // newline
        encoded.append(6)   // 7 literals
        encoded.append(contentsOf: Array("Second.".utf8))
        XCTAssertEqual(String(decoding: MOBIReader.decompress(encoded) ?? Data(), as: UTF8.self),
                       "Hello world\nSecond.")
        XCTAssertNil(MOBIReader.decompress(Data([10, 65]))) // truncated literal run
    }

    func testDJVUTxtChunk() {
        func be32(_ v: UInt32) -> Data { Data([UInt8(v >> 24), UInt8(v >> 16), UInt8(v >> 8), UInt8(v)]) }
        var chunk = Data([0x30, 0]) // version, flags
        chunk.append(be32(1000)); chunk.append(be32(1000)) // page size
        chunk.append(Data(repeating: 0, count: 16)); chunk.append(1) // page zone, 1 object
        chunk.append(2); chunk.append(Data(repeating: 0, count: 16)); chunk.append(2) // line, 2 subobjects
        for word in ["Hello", "world"] {
            chunk.append(3); chunk.append(Data(repeating: 0, count: 16)); chunk.append(0)
            chunk.append(word.data(using: .utf8)!); chunk.append(0)
        }
        XCTAssertEqual(DJVUReader.parseTxtChunk(chunk), "Hello world")
        XCTAssertNil(DJVUReader.parseTxtChunk(Data([0x30])))
    }

    func testLoadFixtureEPUB() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sample.epub")
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("folio-test-\(UUID().uuidString)")
        let doc = try EPUBReader.load(from: url, imageCache: cache)
        XCTAssertEqual(doc.title, "Fixture Book")
        XCTAssertEqual(doc.chapters.count, 2)
        XCTAssertEqual(doc.chapters[0].segments.count, 3)
        XCTAssertEqual(doc.chapters[0].imageFiles.count, 1)
        XCTAssertEqual(doc.toc.map(\.title), ["Chapter One", "Chapter Two"])
    }

    func testLoadFixtureMOBIAndDJVU() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let mobi = try MOBIReader.load(from: dir.appendingPathComponent("Fixtures/sample.mobi"))
        XCTAssertEqual(mobi.title, "Fixture MOBI")
        XCTAssertTrue(mobi.text.contains("Hello MOBI world."))
        let djvu = try DJVUReader.load(from: dir.appendingPathComponent("Fixtures/sample.djvu"))
        XCTAssertEqual(djvu.text, "Hello world")
    }

    func testParseLiveLibGenSearchFixture() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/libgen-search.html")
        let books = LibGenService.parseSearchHTML(try String(contentsOf: url, encoding: .utf8))
        XCTAssertGreaterThanOrEqual(books.count, 10)
        XCTAssertTrue(books.contains { $0.id == "241c2c5cec32d966f64623fcac86c608" })
        XCTAssertTrue(books.allSatisfy { !$0.title.isEmpty })
    }

    func testHTMLToText() {
        let text = EPUBReader.htmlToText("<p>Hello</p><p>World &amp; friends</p><script>var x=1;</script>")
        XCTAssertEqual(text, "Hello\n\nWorld & friends")
    }
}
