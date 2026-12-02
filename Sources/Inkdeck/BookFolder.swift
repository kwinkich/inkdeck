import Foundation

struct BookFolder: Codable {
    let id: UUID
    let path: String
    let bookmark: Data?
    var knownFiles: [String: Stamp]

    struct Stamp: Codable, Equatable {
        let bytes: Int
        let modified: Date
        let created: Date?

        init?(_ values: URLResourceValues) {
            guard let bytes = values.fileSize, let modified = values.contentModificationDate else { return nil }
            self.bytes = bytes
            self.modified = modified
            created = values.creationDate
        }
    }

    struct File {
        let url: URL
        var relativePath: String? = nil
        var stamp: Stamp? = nil
    }

    struct Scan {
        let url: URL
        let folder: BookFolder
        let changed: [File]
        let missingSubtrees: Int
    }

    init(url: URL, id: UUID = UUID(), knownFiles: [String: Stamp] = [:]) {
        self.id = id
        path = url.path
        bookmark = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        self.knownFiles = knownFiles
    }

    func scan(excluding library: URL) throws -> Scan {
        var stale = false
        let bookmarked = bookmark.flatMap {
            try? URL(resolvingBookmarkData: $0, options: [.withoutUI, .withoutMounting],
                     relativeTo: nil, bookmarkDataIsStale: &stale)
        }
        let source = bookmarked ?? URL(fileURLWithPath: path, isDirectory: true)
        let hasAccess = source.startAccessingSecurityScopedResource()
        defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
        let root = source.resolvingSymlinksInPath()
        let libraryPath = library.resolvingSymlinksInPath().path
        guard root.path != libraryPath, !root.path.hasPrefix(libraryPath + "/") else {
            throw InkdeckError.message(L10n.text("Выбери папку вне внутренней библиотеки Inkdeck."))
        }
        guard (try? root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            throw InkdeckError.message(L10n.text("Папка «%@» недоступна. Подключи диск или выбери другую папку.", String(describing: source.lastPathComponent)))
        }

        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
                                        .fileSizeKey, .contentModificationDateKey, .creationDateKey]
        var inaccessible = 0
        guard let items = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                          errorHandler: { _, _ in inaccessible += 1; return true }) else {
            throw InkdeckError.message(L10n.text("Не удалось открыть папку «%@».", String(describing: source.lastPathComponent)))
        }

        var current: [String: Stamp] = [:]
        var changed: [File] = []
        for case let url as URL in items {
            guard let values = try? url.resourceValues(forKeys: keys) else { inaccessible += 1; continue }
            let isCache = values.isDirectory == true && url.lastPathComponent == library.lastPathComponent
                && url.resolvingSymlinksInPath().path == libraryPath
            if values.isSymbolicLink == true || isCache {
                if values.isDirectory == true { items.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true, BookFormat(fileExtension: url.pathExtension) != nil else { continue }
            let relative = url.pathComponents.suffix(items.level).joined(separator: "/")
            let stamp = Stamp(values)
            if let stamp, knownFiles[relative] == stamp {
                current[relative] = stamp
            } else {
                changed.append(File(url: url, relativePath: relative, stamp: stamp))
            }
        }

        // An unreadable subtree is not proof that its previously indexed books were removed.
        if inaccessible > 0 { current.merge(knownFiles) { fresh, _ in fresh } }
        var folder = (stale || source.path != path) ? BookFolder(url: source, id: id) : self
        folder.knownFiles = current
        return Scan(url: source, folder: folder, changed: changed, missingSubtrees: inaccessible)
    }
}
