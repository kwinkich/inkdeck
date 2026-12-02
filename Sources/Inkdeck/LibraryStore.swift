import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var books: [Book] = []
    @Published private(set) var isImporting = false
    @Published private(set) var sourcePath: String?
    @Published private(set) var collections: [BookCollection] = []
    @Published var message: String?

    let root: URL
    private let index: URL
    private let positionsIndex: URL
    private let sourceIndex: URL
    private let collectionsIndex: URL
    private var writable = true
    private var collectionsWritable = true
    private var positionsWritable = true
    private var positions: [String: ReadingPosition] = [:]
    private var positionsDirty = false
    private var pendingSave: Task<Void, Never>?
    private var source: BookFolder?
    private var queuedFolders: Set<UUID> = []
    private var jobs: [ImportJob] = []

    private var catalogue: LibraryJSON<[Book]> {
        LibraryJSON(url: index) { records in
            records.allSatisfy(\.hasValidStructure) && Set(records.map(\.id)).count == records.count
        }
    }

    private var savedPositions: LibraryJSON<[String: ReadingPosition]> { LibraryJSON(url: positionsIndex) }
    private var savedCollections: LibraryJSON<[BookCollection]> {
        LibraryJSON(url: collectionsIndex) { records in Set(records.map(\.id)).count == records.count }
    }

    private enum ImportJob {
        case files([URL])
        case folder(UUID, reportErrors: Bool)
    }

    init(root: URL? = nil) {
        let fm = FileManager.default
        self.root = root ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Inkdeck", isDirectory: true)
        index = self.root.appendingPathComponent("library.json")
        positionsIndex = self.root.appendingPathComponent("positions.json")
        sourceIndex = self.root.appendingPathComponent("source.json")
        collectionsIndex = self.root.appendingPathComponent("collections.json")
        var notices: [String] = []
        do {
            try fm.createDirectory(at: self.root, withIntermediateDirectories: true)
            let loaded = try catalogue.load()
            var records = loaded.value ?? []
            for index in records.indices { records[index].repairReadingPositions() }
            books = records
            if loaded.recovered { notices.append(L10n.text("Каталог восстановлен из предыдущей копии.")) }
        } catch {
            writable = false
            notices.append(L10n.text("Не удалось открыть библиотеку: %@", String(describing: error.localizedDescription)))
        }
        do {
            let loaded = try savedPositions.load()
            positions = loaded.value ?? [:]
            if loaded.recovered { notices.append(L10n.text("Места чтения восстановлены из предыдущей копии.")) }
        } catch {
            positionsWritable = false
            notices.append(L10n.text("Не удалось открыть места чтения: %@", String(describing: error.localizedDescription)))
        }
        do {
            let loaded = try savedCollections.load()
            collections = loaded.value ?? []
            if loaded.recovered { notices.append(L10n.text("Коллекции восстановлены из предыдущей копии.")) }
        } catch {
            collectionsWritable = false
            notices.append(L10n.text("Не удалось открыть коллекции: %@", String(describing: error.localizedDescription)))
        }
        if let data = try? Data(contentsOf: sourceIndex),
           let decoded = try? JSONDecoder().decode(BookFolder.self, from: data) {
            source = decoded
            sourcePath = decoded.path
        }
        if !notices.isEmpty { message = notices.joined(separator: "\n\n") }
    }

    func directory(for book: Book) -> URL {
        root.appendingPathComponent(book.id.uuidString, isDirectory: true)
    }

    func pickBooks() {
        let panel = NSOpenPanel()
        panel.message = L10n.text("Добавь PDF, EPUB, DOCX или FB2 на полку.")
        panel.allowedContentTypes = BookFormat.contentTypes
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { importBooks(panel.urls) }
    }

    func importBooks(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        enqueue(.files(urls))
    }

    func pickSource() {
        let panel = NSOpenPanel()
        panel.message = L10n.text("Выбери папку с книгами. Inkdeck проверит также подпапки.")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if let sourcePath { panel.directoryURL = URL(fileURLWithPath: sourcePath, isDirectory: true) }
        if panel.runModal() == .OK, let url = panel.url { setSource(url) }
    }

    func setSource(_ url: URL?) {
        guard writable else { return }
        do {
            if let url {
                let path = url.resolvingSymlinksInPath().path
                let libraryPath = root.resolvingSymlinksInPath().path
                guard path != libraryPath, !path.hasPrefix(libraryPath + "/") else {
                    throw InkdeckError.message(L10n.text("Выбери папку вне внутренней библиотеки Inkdeck."))
                }
                if path != source?.path {
                    try saveSource(BookFolder(url: url.resolvingSymlinksInPath()))
                }
                refreshSource()
            } else {
                if FileManager.default.fileExists(atPath: sourceIndex.path) {
                    try FileManager.default.removeItem(at: sourceIndex)
                }
                source = nil
                sourcePath = nil
            }
        } catch {
            message = L10n.text("Не удалось сохранить папку-источник: %@", String(describing: error.localizedDescription))
        }
    }

    func refreshSource(reportErrors: Bool = true) {
        guard writable, let source, queuedFolders.insert(source.id).inserted else { return }
        enqueue(.folder(source.id, reportErrors: reportErrors))
    }

    private func enqueue(_ job: ImportJob) {
        guard writable else { return }
        jobs.append(job)
        guard !isImporting else { return }
        isImporting = true
        Task {
            while !jobs.isEmpty {
                switch jobs.removeFirst() {
                case .files(let urls):
                    let result = await importFiles(urls.map { BookFolder.File(url: $0) })
                    report(result.failures)
                case .folder(let id, let reportErrors):
                    await scanSource(id, reportErrors: reportErrors)
                    queuedFolders.remove(id)
                }
            }
            isImporting = false
        }
    }

    private func scanSource(_ id: UUID, reportErrors: Bool) async {
        guard let source, source.id == id else { return }
        let root = root
        do {
            let scan = try await Task.detached(priority: reportErrors ? .userInitiated : .utility) {
                try source.scan(excluding: root)
            }.value
            guard self.source?.id == id else { return }
            let accessing = scan.url.startAccessingSecurityScopedResource()
            defer { if accessing { scan.url.stopAccessingSecurityScopedResource() } }
            let result = await importFiles(scan.changed, sourceID: id)
            guard self.source?.id == id else { return }
            var updated = scan.folder
            updated.knownFiles.merge(result.stamps) { _, new in new }
            if updated.knownFiles != source.knownFiles || updated.path != source.path || updated.bookmark != source.bookmark {
                try saveSource(updated)
            }
            if reportErrors {
                let inaccessible = scan.missingSubtrees > 0 ? [L10n.text("Некоторые файлы или подпапки были недоступны.")] : []
                report(result.failures + inaccessible)
            }
        } catch {
            if reportErrors { report([error.localizedDescription]) }
        }
    }

    private func importFiles(_ files: [BookFolder.File], sourceID: UUID? = nil)
        async -> (stamps: [String: BookFolder.Stamp], failures: [String]) {
        guard !files.isEmpty else { return ([:], []) }
        let root = root
        var fingerprints = Set(books.map(\.fingerprint))
        var prepared: [Book] = []
        var stamps: [String: BookFolder.Stamp] = [:]
        var failures: [String] = []
        do {
            for file in files {
                if let sourceID, source?.id != sourceID { break }
                let known = fingerprints
                do {
                    let book = try await Task.detached(priority: .utility) {
                        try autoreleasepool { try BookImporter.prepare(file.url, in: root, excluding: known) }
                    }.value
                    if let book {
                        fingerprints.insert(book.fingerprint)
                        prepared.append(book)
                    }
                    if let relative = file.relativePath, let stamp = file.stamp { stamps[relative] = stamp }
                } catch {
                    failures.append("\(file.url.lastPathComponent): \(error.localizedDescription)")
                }
                if prepared.count == 16 {
                    try commit(books + prepared)
                    prepared.removeAll(keepingCapacity: true)
                }
            }
            if !prepared.isEmpty { try commit(books + prepared) }
        } catch {
            for book in prepared { try? FileManager.default.removeItem(at: directory(for: book)) }
            stamps.removeAll()
            failures.append(L10n.text("Не удалось сохранить импорт: %@", String(describing: error.localizedDescription)))
        }
        return (stamps, failures)
    }

    private func saveSource(_ folder: BookFolder) throws {
        try JSONEncoder().encode(folder).write(to: sourceIndex, options: .atomic)
        source = folder
        if sourcePath != folder.path { sourcePath = folder.path }
    }

    private func report(_ failures: [String]) {
        guard !failures.isEmpty else { return }
        var lines = Array(failures.prefix(5))
        if failures.count > lines.count { lines.append(L10n.text("Ещё ошибок: %@.", String(describing: failures.count - lines.count))) }
        message = lines.joined(separator: "\n\n")
    }

    func updateDetails(_ book: Book, title: String, author: String, year: String) {
        update(book.id) {
            $0.title = title
            $0.author = author
            $0.year = year
        }
    }

    func saveTextLayout(_ layout: BookTextLayout, for book: Book) {
        guard book.format != .pdf else { return }
        let value = layout.clamped == .standard ? nil : layout.clamped
        guard book.textLayout != value else { return }
        update(book.id) { $0.textLayout = value }
    }

    func collectionNameExists(_ name: String, excluding id: UUID?) -> Bool {
        collections.contains { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    @discardableResult
    func saveCollection(name: String, updating id: UUID? = nil, adding book: UUID? = nil) -> UUID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        guard !collectionNameExists(name, excluding: id) else {
            message = L10n.text("Коллекция «%@» уже есть.", String(describing: name))
            return nil
        }
        var updated = collections
        let collectionID = id ?? UUID()
        if let id {
            guard let index = updated.firstIndex(where: { $0.id == id }) else { return nil }
            updated[index].name = name
        } else {
            updated.append(BookCollection(id: collectionID, name: name, books: book.map { [$0] } ?? []))
        }
        return commitCollections(updated) ? collectionID : nil
    }

    func setBook(_ book: UUID, inCollection id: UUID, isMember: Bool) {
        guard let index = collections.firstIndex(where: { $0.id == id }),
              collections[index].books.contains(book) != isMember,
              books.contains(where: { $0.id == book }) else { return }
        var updated = collections
        if isMember {
            updated[index].books.insert(book)
        } else {
            updated[index].books.remove(book)
        }
        commitCollections(updated)
    }

    func deleteCollection(_ id: UUID) {
        commitCollections(collections.filter { $0.id != id })
    }

    @discardableResult
    private func commitCollections(_ updated: [BookCollection]) -> Bool {
        do {
            guard writable, collectionsWritable else { throw InkdeckError.message(L10n.text("Коллекции недоступны для записи.")) }
            let sorted = updated.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            try savedCollections.save(sorted)
            collections = sorted
            return true
        } catch {
            message = L10n.text("Не удалось сохранить коллекции: %@", String(describing: error.localizedDescription))
            return false
        }
    }

    func position(for book: Book) -> ReadingPosition {
        savedPosition(for: book) ?? ReadingPosition()
    }

    func savedPosition(for book: Book) -> ReadingPosition? {
        let current = positions[book.id.uuidString] ?? (book.position == ReadingPosition() ? nil : book.position)
        return current?.repaired(in: book.units)
    }

    func record(_ position: ReadingPosition, for id: UUID) {
        guard writable, positionsWritable,
              let book = books.first(where: { $0.id == id }), position.isValid(in: book.units),
              positions[id.uuidString] != position else { return }
        positions[id.uuidString] = position
        positionsDirty = true
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.flush() }
        }
    }

    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        guard positionsDirty else { return }
        do {
            try savedPositions.save(positions)
            positionsDirty = false
        } catch {
            message = L10n.text("Не удалось сохранить место чтения: %@", String(describing: error.localizedDescription))
        }
    }

    func save(_ note: ReaderNote, for id: UUID) {
        update(id) { book in
            guard note.position.isValid(in: book.units) else { return }
            if let index = book.notes.firstIndex(where: { $0.id == note.id }) {
                book.notes[index] = note
            } else {
                book.notes.append(note)
            }
        }
    }

    func deleteNote(_ note: ReaderNote, from id: UUID) {
        update(id) { $0.notes.removeAll { $0.id == note.id } }
    }

    func toggleBookmark(_ capture: Capture, for id: UUID) {
        update(id) { book in
            guard capture.position.isValid(in: book.units) else { return }
            var bookmarks = book.bookmarks ?? []
            if let index = bookmarks.firstIndex(where: { $0.isNear(capture.position, format: book.format) }) {
                bookmarks.remove(at: index)
            } else {
                let excerpt = capture.quote.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                bookmarks.append(ReaderBookmark(id: UUID(), position: capture.position, excerpt: String(excerpt.prefix(85))))
            }
            book.bookmarks = bookmarks.isEmpty ? nil : bookmarks
        }
    }

    func deleteBookmark(_ bookmark: ReaderBookmark, from id: UUID) {
        update(id) { book in
            let remaining = (book.bookmarks ?? []).filter { $0.id != bookmark.id }
            book.bookmarks = remaining.isEmpty ? nil : remaining
        }
    }

    func importNotes(into book: Book, at position: ReadingPosition) {
        let panel = NSOpenPanel()
        panel.message = L10n.text("Открой архив Inkdeck (.json) или текстовую заметку (.md, .txt).")
        panel.allowedContentTypes = [.json, .plainText, UTType(filenameExtension: "md") ?? .text]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        importNotes(panel.urls, into: book, at: position)
    }

    func importNotes(_ urls: [URL], into book: Book, at position: ReadingPosition) {
        do {
            guard position.isValid(in: book.units) else {
                throw InkdeckError.message(L10n.text("Текущая позиция чтения некорректна."))
            }
            var imported: [ReaderNote] = []
            for url in urls {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 5_000_000 else { throw InkdeckError.message(L10n.text("Файл заметок больше 5 МБ.")) }
                let data = try Data(contentsOf: url)
                if url.pathExtension.lowercased() == "json" {
                    let archive = try JSONDecoder().decode(NoteArchive.self, from: data)
                    guard archive.version == 1 else { throw InkdeckError.message(L10n.text("Неизвестная версия архива заметок.")) }
                    guard archive.fingerprint == book.fingerprint else {
                        throw InkdeckError.message(L10n.text("Этот архив относится к другой версии книги: «%@».", String(describing: archive.title)))
                    }
                    guard archive.notes.allSatisfy({ $0.position.isValid(in: book.units) }) else {
                        throw InkdeckError.message(L10n.text("В архиве заметок есть некорректная позиция чтения."))
                    }
                    imported += archive.notes
                } else {
                    guard let text = String(data: data, encoding: .utf8) else {
                        throw InkdeckError.message(L10n.text("Текстовая заметка должна быть в UTF‑8."))
                    }
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        imported.append(ReaderNote(quote: "", text: text, position: position))
                    }
                }
            }
            update(book.id) {
                var ids = Set($0.notes.map(\.id))
                $0.notes += imported.filter { ids.insert($0.id).inserted }
            }
        } catch {
            message = L10n.text("Не удалось импортировать заметки: %@", String(describing: error.localizedDescription))
        }
    }

    func exportNotes(from book: Book, markdown: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = markdown ? [UTType(filenameExtension: "md") ?? .plainText] : [.json]
        let title = book.title.replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = "\(title).\(markdown ? "md" : "json")"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data: Data
            if markdown {
                var lines = ["# \(book.title)", book.author, ""]
                for note in book.notes.inReadingOrder {
                    lines.append("## \(book.label(for: note.position))")
                    if !note.quote.isEmpty {
                        lines.append(note.quote.components(separatedBy: .newlines).map { "> \($0)" }.joined(separator: "\n"))
                    }
                    lines += ["", note.text, ""]
                }
                data = Data(lines.joined(separator: "\n").utf8)
            } else {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                data = try encoder.encode(NoteArchive(fingerprint: book.fingerprint, title: book.title, notes: book.notes))
            }
            try data.write(to: url, options: .atomic)
        } catch {
            message = L10n.text("Не удалось экспортировать заметки: %@", String(describing: error.localizedDescription))
        }
    }

    private func update(_ id: UUID, _ change: (inout Book) -> Void) {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return }
        var updated = books
        change(&updated[index])
        do {
            try commit(updated)
        } catch {
            message = L10n.text("Не удалось сохранить изменения: %@", String(describing: error.localizedDescription))
        }
    }

    private func commit(_ updated: [Book]) throws {
        try write(updated)
        books = updated
    }

    private func write(_ books: [Book]) throws {
        guard writable else { throw InkdeckError.message(L10n.text("Библиотека недоступна для записи.")) }
        try catalogue.save(books)
    }
}

extension Array where Element == ReaderNote {
    var inReadingOrder: [ReaderNote] {
        sorted {
            ($0.position.unit, $0.position.progress, $0.created)
            < ($1.position.unit, $1.position.progress, $1.created)
        }
    }
}
