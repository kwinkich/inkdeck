import Foundation
import PDFKit

enum BookTextSearch {
    struct Hit: Identifiable {
        let position: ReadingPosition
        let text: String
        let excerpt: String

        var id: String { "\(position.unit):\(position.textOffset ?? 0)" }
    }

    static let limit = 200

    static func find(_ query: String, in book: Book, directory: URL) -> [Hit] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty,
              let pattern = try? NSRegularExpression(
                pattern: words.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"\s+"#),
                options: .caseInsensitive
              ) else { return [] }

        var hits: [Hit] = []
        func search(_ string: String, unit: Int, page: PDFPage? = nil) {
            let text = string as NSString
            pattern.enumerateMatches(in: string, range: NSRange(location: 0, length: text.length)) { match, _, stop in
                if Task.isCancelled || hits.count >= limit {
                    stop.pointee = true
                    return
                }
                guard let range = match?.range else { return }
                var location = ReadingPosition(unit: unit, progress: Double(range.location) / Double(text.length),
                                               textOffset: range.location, textLength: range.length)
                if let page {
                    guard let selection = page.selection(for: range) else { return }
                    location.pdfRect = selection.bounds(for: page)
                    location.pdfSpans = [PDFTextSpan(page: unit, location: range.location, length: range.length)]
                }
                let start = max(0, range.location - 55)
                let end = min(text.length, NSMaxRange(range) + 70)
                let snippet = text.substring(with: text.rangeOfComposedCharacterSequences(
                    for: NSRange(location: start, length: end - start)
                ))
                let excerpt = (start > 0 ? "…" : "") +
                    snippet.split(whereSeparator: \.isWhitespace).joined(separator: " ") +
                    (end < text.length ? "…" : "")
                hits.append(Hit(position: location, text: text.substring(with: range), excerpt: excerpt))
            }
        }

        if book.format == .pdf {
            if let document = PDFDocument(url: directory.appendingPathComponent(book.originalPath)) {
                for unit in 0..<document.pageCount {
                    if Task.isCancelled || hits.count >= limit { break }
                    if let page = document.page(at: unit), let text = page.string {
                        search(text, unit: unit, page: page)
                    }
                }
            }
        } else {
            let pages = directory.appendingPathComponent("pages", isDirectory: true)
            for (unit, chapter) in book.chapters.enumerated() {
                if Task.isCancelled || hits.count >= limit { break }
                let url = pages.appendingPathComponent(chapter.path)
                if let text = BookMarkup.text(at: url, epub: book.format == .epub) {
                    search(text, unit: unit)
                }
            }
        }
        return hits
    }
}
