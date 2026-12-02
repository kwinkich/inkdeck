import Foundation
import libxml2
import ZIPFoundation

enum WordConverter {
    static func convert(_ url: URL, in directory: URL, to html: URL) throws -> Data? {
        let staging = directory.appendingPathComponent("word-import", isDirectory: true)
        let expanded = staging.appendingPathComponent("contents", isDirectory: true)
        let source = try Archive(url: url, accessMode: .read)
        let fm = FileManager.default
        try fm.createDirectory(at: expanded, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        let verifiedURL = staging.appendingPathComponent("verified.docx")
        let verified = try Archive(url: verifiedURL, accessMode: .create)
        var budget = BookArchive(maximumOutput: 256_000_000)
        var count = 0
        var metadata: Data?
        for entry in source where entry.type != .directory {
            count += 1
            guard entry.type == .file, BookArchive.components(of: entry.path) != nil else {
                throw InkdeckError.message(L10n.text("В DOCX есть недопустимый путь к файлу."))
            }
            guard count <= 12_000 else { throw BookArchive.tooLarge }
            let file = expanded.appendingPathComponent(entry.path)
            let isMetadata = entry.path.lowercased() == "docprops/core.xml"
            let isRelationships = file.pathExtension.lowercased() == "rels"
            let isXML = isRelationships || file.pathExtension.lowercased() == "xml"
            let limit = isMetadata ? 1_000_000 : (isXML ? 24_000_000 : 64_000_000)
            try budget.extract(entry, from: source, to: file, entryLimit: limit)
            if isXML {
                let data = try Data(contentsOf: file, options: .mappedIfSafe)
                try BookXMLPolicy.inspect(data) { node in
                    if isRelationships { try validateRelationship(node) }
                }
                // Copy mapped bytes before the staging directory is removed.
                if isMetadata { metadata = Data(data) }
            }
            try verified.addEntry(with: entry.path, relativeTo: expanded, compressionMethod: .deflate)
        }
        guard count > 0 else { throw InkdeckError.message(L10n.text("В DOCX нет документов для чтения.")) }
        try fm.createDirectory(at: html.deletingLastPathComponent(), withIntermediateDirectories: true)
        try render(verifiedURL, to: html)
        return metadata
    }

    private static func validateRelationship(_ node: xmlTextReaderPtr) throws {
        let type = xmlTextReaderGetAttribute(node, "Type")
        defer { if let type { xmlFree(type) } }
        let hyperlinkTypes = [
            "http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink",
            "http://purl.oclc.org/ooxml/officeDocument/relationships/hyperlink"
        ]
        let hyperlink = type.map { hyperlinkTypes.contains(String(cString: $0)) } ?? false

        let mode = xmlTextReaderGetAttribute(node, "TargetMode")
        defer { if let mode { xmlFree(mode) } }
        let externalMode = mode.map {
            String(cString: $0).caseInsensitiveCompare("External") == .orderedSame
        } ?? false

        let target = xmlTextReaderGetAttribute(node, "Target")
        defer { if let target { xmlFree(target) } }
        let targetValue = target.map { String(cString: $0) } ?? ""
        let hasScheme = URLComponents(string: targetValue)?.scheme != nil

        // Hyperlinks are just emitted into the converted HTML and are never fetched
        // by the converter. Every other external target is refused before textutil runs.
        guard hyperlink || (!externalMode && !hasScheme) else {
            throw InkdeckError.message(L10n.text("DOCX с внешними вложениями не поддерживается."))
        }
    }

    private static func render(_ url: URL, to html: URL) throws {
        let result: BoundedCommand.Result
        do {
            result = try BoundedCommand.run(
                URL(fileURLWithPath: "/usr/bin/textutil"),
                arguments: ["-format", "docx", "-convert", "html", "-encoding", "UTF-8",
                            "-noload", "-stdout", "--", url.path],
                timeout: 25,
                maximumOutput: 48_000_000
            )
        } catch BoundedCommand.Failure.timedOut {
            throw InkdeckError.message(L10n.text("Преобразование DOCX заняло слишком много времени."))
        } catch BoundedCommand.Failure.outputTooLarge {
            throw BookArchive.tooLarge
        }
        guard result.status == 0, !result.data.isEmpty else {
            throw InkdeckError.message(L10n.text("Не удалось прочитать DOCX. Попробуй открыть его в Pages и сохранить заново."))
        }
        try result.data.write(to: html, options: .atomic)
    }
}
