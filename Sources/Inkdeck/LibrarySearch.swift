import Foundation

struct LibrarySearch {
    struct Hit: Identifiable, Equatable {
        struct ID: Hashable {
            let book: UUID
            let note: UUID?
        }

        let id: ID
        let title: String
        let context: String
        let location: String
        var highlight: HighlightColor?
    }

    private struct Entry {
        let hit: Hit
        let title: String
        let metadata: String
        var note = ""
        var quote = ""
        var excerpt = ""
    }

    private let books: [Entry]
    private let notes: [Entry]

    init(books: [Book]) {
        var entries: [Entry] = []
        var annotations: [Entry] = []
        for book in books {
            let title = Self.fold(book.title)
            let metadata = Self.fold([book.title, book.author, book.year, book.format.rawValue].joined(separator: " "))
            let details = [book.author, book.year].filter { !$0.isEmpty }.joined(separator: " / ")
            entries.append(Entry(hit: Hit(id: .init(book: book.id, note: nil), title: book.title,
                                          context: details, location: book.format.rawValue),
                                 title: title, metadata: metadata))
            for note in book.notes {
                let excerpt = Self.snippet(note.quote)
                let hasComment = !note.text.isEmpty
                let result = Hit(id: .init(book: book.id, note: note.id),
                                 title: hasComment ? Self.snippet(note.text) : "«\(excerpt)»",
                                 context: book.title, location: book.label(for: note.position),
                                 highlight: note.highlight)
                annotations.append(Entry(hit: result, title: title, metadata: metadata, note: Self.fold(note.text),
                                         quote: Self.fold(note.quote), excerpt: excerpt))
            }
        }
        self.books = entries
        notes = annotations
    }

    func results(for query: String, limit: Int = 40) -> [Hit] {
        let words = Self.fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return books.prefix(min(limit, 12)).map(\.hit) }
        let phrase = words.joined(separator: " ")
        var ranked: [(rank: Int, hit: Hit)] = []
        for book in books where words.allSatisfy({ book.metadata.contains($0) }) {
            let rank = book.title == phrase ? 0 : book.title.hasPrefix(phrase) ? 1 : book.title.contains(phrase) ? 2 : 5
            ranked.append((rank, book.hit))
        }
        for note in notes {
            let hasText = words.contains { note.note.contains($0) }
            let hasQuote = words.contains { note.quote.contains($0) }
            guard hasText || hasQuote,
                  words.allSatisfy({ note.note.contains($0) || note.quote.contains($0) || note.metadata.contains($0) })
            else { continue }
            var hit = note.hit
            if hasQuote && !hasText { hit = Hit(id: hit.id, title: "«\(note.excerpt)»", context: hit.context,
                                                location: hit.location, highlight: hit.highlight) }
            ranked.append((note.note.contains(phrase) || note.quote.contains(phrase) ? 3 : 4, hit))
        }
        return ranked.sorted { $0.rank < $1.rank }.prefix(limit).map(\.hit)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    private static func snippet(_ text: String) -> String {
        let flattened = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return flattened.count > 180 ? String(flattened.prefix(180)) + "…" : flattened
    }
}

struct NoteDestination: Equatable {
    var request = UUID()
    let note: UUID
}
