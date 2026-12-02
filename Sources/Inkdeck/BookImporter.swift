import AppKit
import CryptoKit
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import ZIPFoundation

enum BookImporter {
    static func prepare(_ source: URL, in library: URL, excluding fingerprints: Set<String>) throws -> Book? {
        guard let format = BookFormat(fileExtension: source.pathExtension) else {
            throw InkdeckError.message(L10n.text("Выбери файл PDF, EPUB, DOCX или FB2."))
        }
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .creationDateKey, .isRegularFileKey]
        let metadata = try URL(fileURLWithPath: source.path).resourceValues(forKeys: keys)
        guard metadata.isRegularFile == true else { throw InkdeckError.message(L10n.text("Ожидался обычный файл книги.")) }
        let maximum = format == .pdf ? 1_000_000_000 : (format == .epub ? 512_000_000 : 160_000_000)
        guard let size = metadata.fileSize, size > 0, size <= maximum else {
            throw InkdeckError.message(L10n.text("Файл книги пуст или превышает допустимый размер."))
        }

        let id = UUID()
        let directory = library.appendingPathComponent(id.uuidString, isDirectory: true)
        let fm = FileManager.default
        let original = directory.appendingPathComponent("book.\(format.rawValue.lowercased())")
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        do {
            let fingerprint = try copyAndFingerprint(source, to: original, maximum: maximum)
            let afterCopy = try URL(fileURLWithPath: source.path).resourceValues(forKeys: keys)
            guard BookFolder.Stamp(metadata) == BookFolder.Stamp(afterCopy) else {
                throw InkdeckError.message(L10n.text("Файл изменился во время чтения. Повтори импорт."))
            }
            if fingerprints.contains(fingerprint) {
                try fm.removeItem(at: directory)
                return nil
            }
            let fallback = source.deletingPathExtension().lastPathComponent
            switch format {
            case .pdf:
                guard let document = PDFDocument(url: original) else {
                    throw InkdeckError.message(L10n.text("Не удалось прочитать PDF. Проверь, открывается ли он в «Просмотре»."))
                }
                guard !document.isLocked else {
                    throw InkdeckError.message(L10n.text("PDF защищён паролем. Импортируй незаблокированную копию."))
                }
                guard document.pageCount > 0 else {
                    throw InkdeckError.message(L10n.text("В PDF нет страниц."))
                }
                let attributes = document.documentAttributes ?? [:]
                let thumbnail = document.page(at: 0)?.thumbnail(of: NSSize(width: 330, height: 480), for: .cropBox)
                let coverPath = BookCover.save(thumbnail?.cgImage(forProposedRect: nil, context: nil, hints: nil), in: directory)
                let date = attributes[PDFDocumentAttribute.creationDateAttribute] as? Date
                return Book(id: id, format: format, fingerprint: fingerprint,
                            title: clean(attributes[PDFDocumentAttribute.titleAttribute] as? String) ?? fallback,
                            author: clean(attributes[PDFDocumentAttribute.authorAttribute] as? String) ?? "",
                            year: date.map { String(Calendar(identifier: .gregorian).component(.year, from: $0)) } ?? "",
                            coverPath: coverPath, units: document.pageCount)

            case .epub:
                let data = try unpackEPUB(original, into: directory.appendingPathComponent("pages", isDirectory: true))
                return Book(id: id, format: format, fingerprint: fingerprint, title: data.title ?? fallback,
                            author: data.author ?? "", year: data.year ?? "", coverPath: data.cover,
                            units: data.chapters.count, chapters: data.chapters)

            case .fb2:
                let data = try FB2Importer.unpack(
                    original,
                    into: directory.appendingPathComponent("pages", isDirectory: true),
                    bookDirectory: directory
                )
                return Book(id: id, format: format, fingerprint: fingerprint, title: data.title ?? fallback,
                            author: data.author ?? "", year: data.year ?? "", coverPath: data.cover,
                            units: data.chapters.count, chapters: data.chapters)

            case .docx:
                let html = directory.appendingPathComponent("pages/document.html")
                let metadata = try WordConverter.convert(original, in: directory, to: html)
                    .flatMap { try? BookXML(data: $0) }
                let title = clean(metadata?.values["title"]) ?? fallback
                return Book(id: id, format: format, fingerprint: fingerprint, title: title,
                            author: clean(metadata?.values["creator"]) ?? "",
                            year: year(in: metadata?.values["created"]) ?? "",
                            coverPath: nil, units: 1, chapters: [Chapter(path: "document.html", title: title)])
            }
        } catch {
            try? fm.removeItem(at: directory)
            throw error
        }
    }

    private static func copyAndFingerprint(_ url: URL, to copy: URL, maximum: Int) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard FileManager.default.createFile(atPath: copy.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: copy)
        defer { try? output.close() }
        var remaining = maximum
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            guard chunk.count <= remaining else { throw InkdeckError.message(L10n.text("Файл книги превышает допустимый размер.")) }
            try output.write(contentsOf: chunk)
            remaining -= chunk.count
            hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func unpackEPUB(_ url: URL, into outputDirectory: URL) throws -> EPUBContents {
        let archive = try Archive(url: url, accessMode: .read)
        let fm = FileManager.default
        try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let pages = outputDirectory.resolvingSymlinksInPath()
        var count = 0
        var budget = BookArchive(maximumOutput: 512_000_000)
        for entry in archive where entry.type == .file {
            guard BookArchive.components(of: entry.path) != nil else {
                throw InkdeckError.message(L10n.text("В EPUB есть недопустимый путь к файлу."))
            }
            count += 1
            guard count <= 15_000 else {
                throw InkdeckError.message(L10n.text("EPUB слишком велик для импорта."))
            }
            let output = pages.appendingPathComponent(entry.path)
            try budget.extract(entry, from: archive, to: output, entryLimit: 64_000_000)
        }

        let container = try BookXML(url: pages.appendingPathComponent("META-INF/container.xml"))
        guard let path = container.packagePath, let package = resolve(path, from: pages, within: pages) else {
            throw InkdeckError.message(L10n.text("В EPUB не найдено описание книги."))
        }
        let directory = package.deletingLastPathComponent()
        let opf = try BookXML(url: package)
        let navigation = opf.manifest.values.first(where: { $0.media == "application/x-dtbncx+xml" })
            .flatMap { resolve($0.href, from: directory, within: pages) }
        let nav = navigation.flatMap { try? BookXML(url: $0) }
        var chapterTitles: [String: String] = [:]
        if let navigation, let nav {
            for (href, title) in nav.labels {
                if let chapter = resolve(href, from: navigation.deletingLastPathComponent(), within: pages) {
                    chapterTitles[chapter.path] = chapterTitles[chapter.path] ?? title
                }
            }
        }

        let chapters = opf.spine.compactMap { id -> Chapter? in
            guard let item = opf.manifest[id],
                  let file = resolve(item.href, from: directory, within: pages),
                  ["xhtml", "html", "htm", "xml"].contains(file.pathExtension.lowercased()),
                  fm.isReadableFile(atPath: file.path) else { return nil }
            let path = String(file.path.dropFirst(pages.path.count + 1))
            return Chapter(path: path, title: chapterTitles[file.path] ?? "")
        }.enumerated().map { index, chapter in
            Chapter(path: chapter.path, title: clean(chapter.title) ?? L10n.text("Раздел %@", String(describing: index + 1)))
        }
        guard !chapters.isEmpty else {
            throw InkdeckError.message(L10n.text("В EPUB не найдено доступных разделов для чтения."))
        }
        let coverItem = opf.coverID.flatMap { opf.manifest[$0] }
            ?? opf.manifest.values.first(where: { $0.properties.split(separator: " ").contains("cover-image") })
        let cover = coverItem.flatMap { resolve($0.href, from: directory, within: pages) }
            .flatMap(BookCover.thumbnail)
            .flatMap { BookCover.save($0, in: pages.deletingLastPathComponent()) }
        return EPUBContents(title: clean(opf.values["title"]), author: clean(opf.values["creator"]),
                            year: year(in: opf.values["date"]), cover: cover, chapters: chapters)
    }

    private static func resolve(_ href: String, from directory: URL, within pages: URL) -> URL? {
        guard let parts = URLComponents(string: href), parts.scheme == nil, parts.host == nil,
              !parts.path.isEmpty, !parts.path.hasPrefix("/"), !parts.path.contains("\\") else { return nil }
        let file = directory.appendingPathComponent(parts.path).resolvingSymlinksInPath()
        return file.path.hasPrefix(pages.path + "/") ? file : nil
    }

    private static func clean(_ string: String?) -> String? {
        guard let string else { return nil }
        let clean = string.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return clean.isEmpty ? nil : clean
    }

    private static func year(in string: String?) -> String? {
        guard let string, let year = string.range(of: #"\b[0-9]{4}\b"#, options: .regularExpression) else { return nil }
        return String(string[year])
    }
}

enum BookCover {
    static func thumbnail(_ url: URL) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 480,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

    static func save(_ image: CGImage?, in directory: URL) -> String? {
        let file = "cover.png"
        let url = directory.appendingPathComponent(file)
        guard let image, let writer = CGImageDestinationCreateWithURL(url as CFURL,
                                                                      UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(writer, image, nil)
        return CGImageDestinationFinalize(writer) ? file : nil
    }
}

actor ShelfCoverLoader {
    static let shared = ShelfCoverLoader()

    private let cache = NSCache<NSURL, CGImage>()

    private init() {
        cache.countLimit = 48
        cache.totalCostLimit = 16 * 1024 * 1024
    }

    func load(_ url: URL) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let key = url as NSURL
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = BookCover.thumbnail(url) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

private struct EPUBContents {
    let title: String?
    let author: String?
    let year: String?
    let cover: String?
    let chapters: [Chapter]
}

private final class BookXML: NSObject, XMLParserDelegate {
    struct Item {
        let href: String
        let media: String
        let properties: String
    }

    private struct NavPoint {
        var label = ""
        var href: String?
    }

    var values: [String: String] = [:]
    var manifest: [String: Item] = [:]
    var spine: [String] = []
    var packagePath: String?
    var coverID: String?
    var labels: [(String, String)] = []
    private var points: [NavPoint] = []
    private var capture: (name: String, text: String)?

    convenience init(url: URL) throws {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 16_000_000 else { throw InkdeckError.message(L10n.text("Файл метаданных книги слишком велик.")) }
        try self.init(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    init(data: Data) throws {
        super.init()
        try BookXMLPolicy.inspect(data)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = self
        guard parser.parse() else {
            throw InkdeckError.message(L10n.text("Не удалось прочитать метаданные книги."))
        }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "rootfile":
            if packagePath == nil { packagePath = attributes["full-path"] }
        case "meta":
            if attributes["name"] == "cover" { coverID = attributes["content"] }
        case "item":
            if let id = attributes["id"], let href = attributes["href"] {
                manifest[id] = Item(href: href, media: attributes["media-type"] ?? "",
                                    properties: attributes["properties"] ?? "")
            }
        case "itemref":
            if let id = attributes["idref"] { spine.append(id) }
        case "navPoint":
            points.append(NavPoint())
        case "content":
            if let index = points.indices.last { points[index].href = attributes["src"] }
        case "text", "title", "creator", "date", "created":
            capture = (name, "")
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        capture?.text.append(string)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if let captured = capture, captured.name == name {
            if name == "text", let index = points.indices.last {
                points[index].label = captured.text
            } else if values[name] == nil {
                values[name] = captured.text
            }
            capture = nil
        }
        if name == "navPoint", let point = points.popLast(), let href = point.href {
            labels.append((href, point.label))
        }
    }
}
