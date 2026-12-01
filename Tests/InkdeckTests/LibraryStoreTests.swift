import Foundation
import Testing
@testable import Inkdeck

@Suite @MainActor struct LibraryStoreTests {
    @Test func repairsInvalidStoredPositionsOnLoad() throws {
        let temporary = try TemporaryDirectory()
        var stored = makeBook()
        stored.position = ReadingPosition(unit: 4, progress: 0.5)
        stored.notes = [ReaderNote(quote: "q", text: "n",
                                   position: ReadingPosition(unit: 0, progress: 5))]
        stored.bookmarks = [ReaderBookmark(id: UUID(),
                                           position: ReadingPosition(unit: 99, progress: 0.5),
                                           excerpt: "x")]
        try JSONEncoder().encode([stored]).write(to: temporary.file("library.json"))

        let store = LibraryStore(root: temporary.url)
        #expect(store.books.count == 1)
        #expect(store.books[0].position == ReadingPosition(unit: 4, progress: 0.5))
        #expect(store.books[0].notes[0].position.progress == 1)
        #expect(store.books[0].notes[0].position.unit == 0)
        #expect(store.books[0].bookmarks?[0].position.unit == 4)
        #expect(store.books[0].bookmarks?[0].position.progress == 0.5)
    }

    @Test func loadsLegacyCatalogueWithoutNewOptionalFields() throws {
        let temporary = try TemporaryDirectory()
        let book = makeBook()
        let encoded = try JSONEncoder().encode([book])
        var records = try #require(try JSONSerialization.jsonObject(with: encoded) as? [[String: Any]])
        records[0].removeValue(forKey: "bookmarks")
        records[0].removeValue(forKey: "textLayout")
        let legacy = try JSONSerialization.data(withJSONObject: records)
        try legacy.write(to: temporary.file("library.json"))

        let store = LibraryStore(root: temporary.url)
        #expect(store.books.count == 1)
        #expect(store.books[0].id == book.id)
        #expect(store.books[0].chapters == book.chapters)
        #expect(store.books[0].position == book.position)
    }

    @Test func recoversCatalogueFromPreviousCopy() throws {
        let temporary = try TemporaryDirectory()
        let book = makeBook()
        try Data("broken".utf8).write(to: temporary.file("library.json"))
        try JSONEncoder().encode([book]).write(to: temporary.file("library.previous.json"))

        let store = LibraryStore(root: temporary.url)
        #expect(store.books.map(\.id) == [book.id])
        #expect(store.message?.contains("восстановлен") == true)
    }

    @Test func importNotesRejectsOutOfRangePosition() throws {
        let temporary = try TemporaryDirectory()
        let book = makeBook()
        try JSONEncoder().encode([book]).write(to: temporary.file("library.json"))
        let store = LibraryStore(root: temporary.url)

        let archive = NoteArchive(fingerprint: book.fingerprint, title: book.title, notes: [
            ReaderNote(quote: "", text: "bad", position: ReadingPosition(unit: 0, progress: 5))
        ])
        let file = temporary.file("notes.json")
        try JSONEncoder().encode(archive).write(to: file)

        store.importNotes([file], into: book, at: ReadingPosition(unit: 0, progress: 0.1))
        #expect(store.books[0].notes.isEmpty)
        #expect(store.message?.contains("некорректная позиция") == true)
    }

    @Test func importNotesAcceptsValidArchive() throws {
        let temporary = try TemporaryDirectory()
        let book = makeBook()
        try JSONEncoder().encode([book]).write(to: temporary.file("library.json"))
        let store = LibraryStore(root: temporary.url)

        let note = ReaderNote(quote: "quote", text: "text",
                              position: ReadingPosition(unit: 1, progress: 0.25))
        let archive = NoteArchive(fingerprint: book.fingerprint, title: book.title, notes: [note])
        let file = temporary.file("notes.json")
        try JSONEncoder().encode(archive).write(to: file)

        store.importNotes([file], into: book, at: ReadingPosition(unit: 0, progress: 0))
        #expect(store.books[0].notes == [note])
    }

    private func makeBook() -> Book {
        Book(id: UUID(), format: .epub, fingerprint: "fingerprint", title: "Title", author: "",
             year: "", coverPath: nil, units: 5,
             chapters: (0..<5).map { Chapter(path: "chapter-\($0).html", title: "Chapter \($0)") })
    }
}
