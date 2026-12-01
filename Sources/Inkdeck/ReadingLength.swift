import Foundation
import libxml2

struct ReadingLength: Codable {
    // Store cumulative lengths so a long chapter contributes more than a short one.
    private let chapterEnds: [Int]

    init(chapterLengths: [Int]) {
        var total = 0
        chapterEnds = chapterLengths.map {
            total += max(1, $0)
            return total
        }
    }

    var estimatedPages: Int {
        // A reference page holds about 1,500 non-whitespace characters.
        max(1, Int(ceil(Double(chapterEnds.last ?? 0) / 1_500)))
    }

    func fraction(at position: ReadingPosition) -> Double {
        guard let total = chapterEnds.last, total > 0 else { return 0 }
        let unit = min(max(position.unit, 0), chapterEnds.count - 1)
        let start = unit == 0 ? 0 : chapterEnds[unit - 1]
        return (Double(start) + Double(chapterEnds[unit] - start) * position.unitProgress) / Double(total)
    }

    func matches(chapterCount: Int) -> Bool {
        chapterEnds.count == chapterCount && (chapterEnds.first ?? 0) > 0 &&
            zip(chapterEnds, chapterEnds.dropFirst()).allSatisfy { $0 < $1 }
    }
}

actor ReadingLengthLoader {
    static let shared = ReadingLengthLoader()

    func load(_ book: Book, in directory: URL) -> ReadingLength? {
        guard book.format != .pdf, !book.chapters.isEmpty, !Task.isCancelled else { return nil }
        let cache = directory.appendingPathComponent("reading-length-v1.json")
        if let data = try? Data(contentsOf: cache),
           let length = try? JSONDecoder().decode(ReadingLength.self, from: data),
           length.matches(chapterCount: book.chapters.count) {
            return length
        }

        let pages = directory.appendingPathComponent("pages", isDirectory: true)
        var counts: [Int] = []
        for chapter in book.chapters {
            guard !Task.isCancelled,
                  let text = BookMarkup.text(at: pages.appendingPathComponent(chapter.path), epub: book.format == .epub)
            else { return nil }
            counts.append(text.unicodeScalars.count { !$0.properties.isWhitespace })
        }
        let length = ReadingLength(chapterLengths: counts)
        if let data = try? JSONEncoder().encode(length) {
            try? data.write(to: cache, options: .atomic)
        }
        return length
    }
}

enum BookMarkup {
    static func text(at url: URL, epub: Bool) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let size = Int32(exactly: data.count), size > 0 else { return nil }
        return data.withUnsafeBytes { bytes in
            let source = bytes.bindMemory(to: CChar.self).baseAddress
            let xmlOptions = XML_PARSE_NONET.rawValue | XML_PARSE_NOERROR.rawValue | XML_PARSE_NOWARNING.rawValue
            let htmlOptions = HTML_PARSE_NONET.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue
            let xml = epub ? xmlReadMemory(source, size, nil, nil, Int32(xmlOptions)) : nil
            guard let document = xml ?? htmlReadMemory(source, size, nil, nil, Int32(htmlOptions)) else { return nil }
            defer { xmlFreeDoc(document) }
            var text = ""
            appendText(xmlDocGetRootElement(document), to: &text)
            return text
        }
    }

    private static func appendText(_ first: xmlNodePtr?, to text: inout String) {
        var node = first
        while let current = node {
            let value = current.pointee
            switch value.type {
            case XML_TEXT_NODE, XML_CDATA_SECTION_NODE:
                if let content = value.content {
                    text.append(String(cString: content))
                }
            case XML_ELEMENT_NODE:
                let name = String(cString: value.name)
                if name != "head", name != "script", name != "style" {
                    appendText(value.children, to: &text)
                }
            default:
                break
            }
            node = value.next
        }
    }
}
