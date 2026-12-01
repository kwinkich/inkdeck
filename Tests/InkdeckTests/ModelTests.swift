import Foundation
import Testing
@testable import Inkdeck

@Suite struct ModelTests {
    @Test func positionValidationRejectsInvalidValues() {
        #expect(ReadingPosition(unit: 3, progress: 0.25).isValid(in: 10))
        #expect(!ReadingPosition(unit: 10, progress: 0.25).isValid(in: 10))
        #expect(!ReadingPosition(unit: -1, progress: 0.25).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: 1.01).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: -0.01).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: .nan).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: .infinity).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: 0, textOffset: -1).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: 0, textOffset: Int.max, textLength: 2).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: 0, textLength: -1).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: 0, pdfRect:
            CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1)).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: 0, pdfRect:
            CGRect(x: 0, y: 0, width: -1, height: 1)).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: 0, pdfViewport:
            CGPoint(x: 20_000_000, y: 0)).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: 0, pdfSpans:
            [PDFTextSpan(page: 10, location: 0, length: 1)]).isValid(in: 10))
        #expect(!ReadingPosition(unit: 0, progress: 0, pdfSpans:
            [PDFTextSpan(page: 0, location: 0, length: 0)]).isValid(in: 10))
    }

    @Test func repairClampsProgressAndUnit() {
        let repaired = ReadingPosition(unit: 99, progress: 7).repaired(in: 5)
        #expect(repaired.unit == 4)
        #expect(repaired.progress == 1)

        let nan = ReadingPosition(unit: 2, progress: .nan).repaired(in: 5)
        #expect(nan.unit == 2)
        #expect(nan.progress == 0)

        #expect(ReadingPosition(unit: 1, progress: 0.5).repaired(in: 5) ==
            ReadingPosition(unit: 1, progress: 0.5))
    }

    @Test func fractionAndLabelStayBounded() {
        #expect(abs(ReadingPosition(unit: 99, progress: 5).fraction(in: 4) - 1) < 0.0001)
        #expect(abs(ReadingPosition(unit: 0, progress: 0.5).fraction(in: 4) - 0.125) < 0.0001)

        let book = Book(id: UUID(), format: .epub, fingerprint: "x", title: "T", author: "",
                        year: "", coverPath: nil, units: 1,
                        chapters: [Chapter(path: "one.html", title: "Первый")])
        #expect(book.label(for: ReadingPosition(unit: 0)) == "Первый")
        #expect(book.label(for: ReadingPosition(unit: 9)) == "Первый")

        let broken = Book(id: UUID(), format: .epub, fingerprint: "x", title: "T", author: "",
                          year: "", coverPath: nil, units: 1, chapters: [])
        #expect(broken.label(for: ReadingPosition(unit: 0)) == "Раздел 1")
    }

    @Test func bookStructureValidationRejectsUnsafePaths() {
        let ok = Book(id: UUID(), format: .epub, fingerprint: "x", title: "T", author: "",
                      year: "", coverPath: "cover.png", units: 1,
                      chapters: [Chapter(path: "pages/one.html", title: "One")])
        #expect(ok.hasValidStructure)

        let traversal = Book(id: UUID(), format: .epub, fingerprint: "x", title: "T", author: "",
                             year: "", coverPath: nil, units: 1,
                             chapters: [Chapter(path: "../one.html", title: "One")])
        #expect(!traversal.hasValidStructure)

        let mismatch = Book(id: UUID(), format: .epub, fingerprint: "x", title: "T", author: "",
                            year: "", coverPath: nil, units: 2,
                            chapters: [Chapter(path: "one.html", title: "One")])
        #expect(!mismatch.hasValidStructure)
    }
}
