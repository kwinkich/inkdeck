import Foundation
import UniformTypeIdentifiers

enum BookFormat: String, Codable {
    case pdf = "PDF"
    case epub = "EPUB"
    case docx = "DOCX"
    case fb2 = "FB2"

    init?(fileExtension: String) {
        self.init(rawValue: fileExtension.uppercased())
    }

    static let fictionBookType = UTType(filenameExtension: "fb2")
        ?? UTType(importedAs: "com.gribuser.fb2", conformingTo: .xml)
    static let contentTypes: [UTType] = [.pdf, .epub, UTType(filenameExtension: "docx")!, fictionBookType]
}

struct Chapter: Codable, Equatable {
    let path: String
    let title: String
}

struct ReadingPosition: Codable, Equatable {
    var unit = 0
    var progress = 0.0
    var textOffset: Int?
    var textLength: Int?
    var pdfRect: CGRect?
    var pdfSpans: [PDFTextSpan]?
    var pdfViewport: CGPoint?

    var unitProgress: Double { progress.isFinite ? min(max(progress, 0), 1) : 0 }

    func isValid(in units: Int) -> Bool {
        guard units > 0, (0..<units).contains(unit), progress == unitProgress,
              validTextRange(offset: textOffset ?? 0, length: textLength ?? 0) else { return false }
        if let rect = pdfRect {
            guard [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height].allSatisfy(Self.validCoordinate),
                  rect.size.width >= 0, rect.size.height >= 0 else { return false }
        }
        if let point = pdfViewport, !Self.validCoordinate(point.x) || !Self.validCoordinate(point.y) { return false }
        return pdfSpans?.allSatisfy {
            (0..<units).contains($0.page) && $0.length > 0 && validTextRange(offset: $0.location, length: $0.length)
        } ?? true
    }

    func repaired(in units: Int) -> Self {
        guard !isValid(in: units) else { return self }
        return Self(unit: min(max(unit, 0), max(1, units) - 1), progress: unitProgress)
    }

    private func validTextRange(offset: Int, length: Int) -> Bool {
        offset >= 0 && length >= 0 && length <= Int(Int32.max) && offset <= Int(Int32.max) - length
    }

    private static func validCoordinate(_ value: CGFloat) -> Bool {
        value.isFinite && abs(value) <= 10_000_000
    }

    func fraction(in units: Int) -> Double {
        guard units > 0 else { return 0 }
        let unit = min(max(self.unit, 0), units - 1)
        return (Double(unit) + unitProgress) / Double(units)
    }

    func matchesSelection(_ other: ReadingPosition) -> Bool {
        guard unit == other.unit else { return false }
        if let textOffset { return textOffset == other.textOffset && textLength == other.textLength }
        if let pdfSpans, !pdfSpans.isEmpty { return pdfSpans == other.pdfSpans }
        if let pdfRect { return pdfRect == other.pdfRect }
        return false
    }
}

struct PDFTextSpan: Codable, Equatable {
    let page: Int
    let location: Int
    let length: Int
}

enum HighlightColor: String, Codable, CaseIterable, Identifiable {
    case yellow, green, blue, pink, violet

    var id: Self { self }

    var name: String {
        switch self {
        case .yellow: return L10n.text("Жёлтый")
        case .green: return L10n.text("Зелёный")
        case .blue: return L10n.text("Голубой")
        case .pink: return L10n.text("Розовый")
        case .violet: return L10n.text("Сиреневый")
        }
    }

    var rgb: (Int, Int, Int) {
        switch self {
        case .yellow: return (248, 213, 107)
        case .green: return (149, 211, 126)
        case .blue: return (127, 194, 242)
        case .pink: return (249, 160, 181)
        case .violet: return (191, 164, 234)
        }
    }

    var css: String { "rgb(\(rgb.0), \(rgb.1), \(rgb.2))" }
}

struct ReaderNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var created = Date()
    var quote: String
    var text: String
    var position: ReadingPosition
    var highlight: HighlightColor?

    var isHighlightOnly: Bool { highlight != nil && text.isEmpty }

    var textHighlight: TextHighlight? {
        highlight.map { TextHighlight(position: position, color: $0) }
    }
}

struct TextHighlight: Equatable {
    let position: ReadingPosition
    let color: HighlightColor
}

struct Capture {
    var quote = ""
    var position: ReadingPosition
}

struct ReaderJump: Equatable {
    var id = UUID()
    var position: ReadingPosition
    var fragment: String?
    var emphasize = true
    var match: String?
}

struct BookTextLayout: Codable, Equatable {
    var scale = 100.0
    var width = 47.0
    var spacing = 166.0

    static let standard = BookTextLayout()
    static let scaleRange = 75.0...160.0
    static let widthRange = 28.0...75.0
    static let spacingRange = 120.0...235.0

    var clamped: Self {
        Self(scale: min(max(scale, Self.scaleRange.lowerBound), Self.scaleRange.upperBound),
             width: min(max(width, Self.widthRange.lowerBound), Self.widthRange.upperBound),
             spacing: min(max(spacing, Self.spacingRange.lowerBound), Self.spacingRange.upperBound))
    }
}

struct BookCollection: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var books: Set<UUID>
}

struct ReaderBookmark: Identifiable, Codable, Equatable {
    let id: UUID
    var position: ReadingPosition
    let excerpt: String

    func isNear(_ other: ReadingPosition, format: BookFormat) -> Bool {
        guard position.unit == other.unit else { return false }
        if format == .pdf { return true }
        if let offset = position.textOffset, let anchor = other.textOffset {
            return abs(Double(offset) - Double(anchor)) < 45
        }
        return abs(position.unitProgress - other.unitProgress) <= 0.012
    }
}

struct Book: Identifiable, Codable, Equatable {
    let id: UUID
    let format: BookFormat
    let fingerprint: String
    var title: String
    var author: String
    var year: String
    let coverPath: String?
    let units: Int
    var chapters: [Chapter] = []
    var position = ReadingPosition()
    var notes: [ReaderNote] = []
    var textLayout: BookTextLayout?
    var bookmarks: [ReaderBookmark]?

    var originalPath: String { "book.\(format.rawValue.lowercased())" }

    var hasValidStructure: Bool {
        units > 0 && (format == .pdf || (chapters.count == units &&
            chapters.allSatisfy { BookArchive.components(of: $0.path) != nil })) &&
            (coverPath.map { BookArchive.components(of: $0) != nil } ?? true)
    }

    mutating func repairReadingPositions() {
        position = position.repaired(in: units)
        for index in notes.indices { notes[index].position = notes[index].position.repaired(in: units) }
        if var saved = bookmarks {
            for index in saved.indices { saved[index].position = saved[index].position.repaired(in: units) }
            bookmarks = saved
        }
    }

    func label(for position: ReadingPosition) -> String {
        let unit = min(max(position.unit, 0), max(units - 1, 0))
        guard format != .pdf else { return L10n.text("стр. %@", String(describing: unit + 1)) }
        return chapters.indices.contains(unit) ? chapters[unit].title : L10n.text("Раздел %@", String(describing: unit + 1))
    }
}

struct NoteArchive: Codable {
    var version = 1
    var fingerprint: String
    var title: String
    var notes: [ReaderNote]
}

enum InkdeckError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}
