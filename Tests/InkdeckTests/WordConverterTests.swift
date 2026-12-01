import Foundation
import Testing
@testable import Inkdeck

@Suite struct WordConverterTests {
    @Test func convertsFixtureAndReadsMetadata() throws {
        let temporary = try TemporaryDirectory()
        let book = temporary.file("book")
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)
        let html = book.appendingPathComponent("pages/document.html")

        let metadata = try #require(try WordConverter.convert(TestFiles.fixture("sample.docx"),
                                                              in: book, to: html))
        let metadataText = String(decoding: metadata, as: UTF8.self)
        #expect(metadataText.contains("coreProperties"))

        let output = try String(contentsOf: html, encoding: .utf8)
        #expect(output.contains("Word Sample"))
        #expect(output.contains("Inkdeck Word sample quote."))
    }

    @Test func rejectsExternalNonHyperlinkRelationship() throws {
        let temporary = try TemporaryDirectory()
        let docx = temporary.file("external.docx")
        let relationships = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1"
            Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/attachedTemplate"
            Target="file:///etc/passwd" TargetMode="External"/>
        </Relationships>
        """
        let document = """
        <?xml version="1.0" encoding="UTF-8"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:body><w:p><w:r><w:t>text</w:t></w:r></w:p></w:body>
        </w:document>
        """
        try makeArchive(at: docx, entries: [
            ArchiveEntry("word/document.xml", document),
            ArchiveEntry("word/_rels/document.xml.rels", relationships)
        ])

        let book = temporary.file("book")
        let html = book.appendingPathComponent("pages/document.html")
        expectThrowsMessage(containing: "внешними вложениями") {
            try WordConverter.convert(docx, in: book, to: html)
        }
        #expect(!FileManager.default.fileExists(atPath: html.path))
    }

    @Test func rejectsPathTraversalEntry() throws {
        let temporary = try TemporaryDirectory()
        let docx = temporary.file("traversal.docx")
        try makeArchive(at: docx, entries: [
            ArchiveEntry("../escape.xml", "<x/>", method: .none)
        ])
        let book = temporary.file("book")
        let html = book.appendingPathComponent("pages/document.html")
        expectThrowsMessage(containing: "недопустимый путь") {
            try WordConverter.convert(docx, in: book, to: html)
        }
    }
}
