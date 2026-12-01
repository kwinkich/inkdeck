import Foundation
import Testing
@testable import Inkdeck

@Suite struct ImporterTests {
    @Test func importsEverySupportedFormat() throws {
        let temporary = try TemporaryDirectory()
        let library = temporary.file("library")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)

        let pdf = try #require(try BookImporter.prepare(TestFiles.fixture("sample.pdf"),
                                                        in: library, excluding: []))
        #expect(pdf.format == .pdf)
        #expect(pdf.units == 1)
        #expect(pdf.coverPath != nil)

        let epub = try #require(try BookImporter.prepare(TestFiles.fixture("sample.epub"),
                                                         in: library, excluding: []))
        #expect(epub.format == .epub)
        #expect(epub.units == 2)
        #expect(epub.chapters.count == 2)

        let docx = try #require(try BookImporter.prepare(TestFiles.fixture("sample.docx"),
                                                         in: library, excluding: []))
        #expect(docx.format == .docx)
        #expect(docx.units == 1)
        #expect(docx.chapters.first?.path == "document.html")

        let fb2 = try #require(try BookImporter.prepare(TestFiles.fixture("sample.fb2"),
                                                        in: library, excluding: []))
        #expect(fb2.format == .fb2)
        #expect(fb2.units == 6)
        #expect(fb2.chapters.count == 6)

        for book in [pdf, epub, docx, fb2] {
            let directory = library.appendingPathComponent(book.id.uuidString)
            #expect(FileManager.default.fileExists(atPath:
                directory.appendingPathComponent(book.originalPath).path))
            #expect(book.hasValidStructure)
        }
    }

    @Test func skipsDuplicateFingerprintAndCleansDirectory() throws {
        let temporary = try TemporaryDirectory()
        let library = temporary.file("library")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)

        let first = try #require(try BookImporter.prepare(TestFiles.fixture("sample.epub"),
                                                          in: library, excluding: []))
        let duplicate = try BookImporter.prepare(TestFiles.fixture("sample.epub"),
                                                 in: library, excluding: [first.fingerprint])
        #expect(duplicate == nil)
        let contents = try FileManager.default.contentsOfDirectory(atPath: library.path)
        #expect(contents == [first.id.uuidString])
    }

    @Test func rejectsUnknownAndEmptyFiles() throws {
        let temporary = try TemporaryDirectory()
        let library = temporary.file("library")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)

        let text = temporary.file("book.txt")
        try Data("not a book".utf8).write(to: text)
        expectThrowsMessage(containing: "PDF, EPUB") {
            try BookImporter.prepare(text, in: library, excluding: [])
        }

        let empty = temporary.file("empty.pdf")
        FileManager.default.createFile(atPath: empty.path, contents: Data())
        expectThrowsMessage(containing: "пуст") {
            try BookImporter.prepare(empty, in: library, excluding: [])
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: library.path).isEmpty)
    }

    @Test func rejectsOversizedSourceBeforeCopying() throws {
        let temporary = try TemporaryDirectory()
        let library = temporary.file("library")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        let huge = temporary.file("huge.fb2")
        #expect(FileManager.default.createFile(atPath: huge.path, contents: nil))
        let handle = try FileHandle(forWritingTo: huge)
        try handle.truncate(atOffset: 160_000_001)
        try handle.close()

        expectThrowsMessage(containing: "превышает") {
            try BookImporter.prepare(huge, in: library, excluding: [])
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: library.path).isEmpty)
    }

    @Test func rejectsEPUBPathTraversalBeforeWritingOutsideLibrary() throws {
        let temporary = try TemporaryDirectory()
        let library = temporary.file("library")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        let epub = temporary.file("traversal.epub")
        try makeArchive(at: epub, entries: [
            ArchiveEntry("../escape.xml", "<x/>")
        ])

        expectThrowsMessage(containing: "недопустимый путь") {
            try BookImporter.prepare(epub, in: library, excluding: [])
        }
        #expect(!FileManager.default.fileExists(atPath: temporary.file("escape.xml").path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: library.path).isEmpty)
    }
}
