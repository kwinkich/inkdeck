import Foundation

enum FB2Importer {
    struct Contents {
        let title: String?
        let author: String?
        let year: String?
        let cover: String?
        let chapters: [Chapter]
    }

    private struct Source {
        let title: String
        let nodes: [XMLNode]
        let file: String
    }

    static func unpack(_ url: URL, into pages: URL, bookDirectory: URL) throws -> Contents {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= 160_000_000 else {
            throw InkdeckError.message(L10n.text("FB2 слишком большой для импорта."))
        }
        let xml = normalizedXML(data)
        try BookXMLPolicy.inspect(xml)
        let document: XMLDocument
        do {
            document = try XMLDocument(data: xml, options: [.nodeLoadExternalEntitiesNever])
        } catch {
            throw InkdeckError.message(L10n.text("Не удалось прочитать FB2. Проверь, что это корректный XML-файл."))
        }
        guard let root = document.rootElement(), local(root) == "FictionBook" else {
            throw InkdeckError.message(L10n.text("В файле нет корневого элемента FictionBook."))
        }

        let fm = FileManager.default
        try fm.createDirectory(at: pages, withIntermediateDirectories: true)
        let imagesDirectory = pages.appendingPathComponent("images", isDirectory: true)
        try fm.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)

        let description = child(root, "description")
        let titleInfo = description.flatMap { child($0, "title-info") }
        let title = clean(titleInfo.flatMap { child($0, "book-title")?.stringValue })
        let author = authors(in: titleInfo)
        let year = year(in: titleInfo.flatMap { child($0, "date") })
        let coverHref = titleInfo.flatMap { child($0, "coverpage") }
            .flatMap { child($0, "image") }
            .flatMap(href)
        let images = try extractImages(root, into: imagesDirectory)
        var cover: String?
        if let coverHref, let id = imageID(coverHref), let imageURL = images.urls[id] {
            cover = BookCover.thumbnail(imageURL).flatMap { BookCover.save($0, in: bookDirectory) }
        }

        let bodies = children(root, named: "body")
        guard !bodies.isEmpty else {
            throw InkdeckError.message(L10n.text("В FB2 не найдено текста книги."))
        }
        let mainBody = bodies.first {
            (($0.attribute(forName: "name")?.stringValue) ?? "").lowercased() != "notes"
        } ?? bodies[0]
        let notesBody = bodies.first {
            (($0.attribute(forName: "name")?.stringValue) ?? "").lowercased() == "notes"
        }

        var sources: [Source] = []
        var idToFile: [String: String] = [:]
        var chapterNumber = 0
        var untitled = 0
        func addSource(_ title: String?, _ nodes: [XMLNode]) -> String {
            chapterNumber += 1
            let name: String
            if let title = clean(title) {
                name = displayTitle(title)
            } else {
                untitled += 1
                name = L10n.text("Раздел %@", String(describing: untitled))
            }
            let file = String(format: "chapter-%03d.html", chapterNumber)
            sources.append(Source(title: name, nodes: nodes, file: file))
            return file
        }

        func addSections(_ section: XMLElement, depth: Int = 0) -> String? {
            let identifier = section.attribute(forName: "id")?.stringValue
            let nested = children(section, named: "section")
            if nested.isEmpty || depth >= 64 {
                let file = addSource(titleText(section), [section])
                if let identifier, !identifier.isEmpty { idToFile[identifier] = file }
                return file
            }

            let own = (section.children ?? []).filter { node in
                guard let element = node as? XMLElement else { return true }
                return local(element) != "section"
            }
            var first: String?
            if hasOwnProse(own) {
                let file = addSource(titleText(section), own)
                if let identifier, !identifier.isEmpty { idToFile[identifier] = file }
                first = file
            }
            for child in nested {
                if let file = addSections(child, depth: depth + 1) {
                    if first == nil { first = file }
                }
            }
            if let identifier, !identifier.isEmpty, let first, idToFile[identifier] == nil {
                idToFile[identifier] = first
            }
            return first
        }

        var pending: [XMLNode] = []
        func flushPending() {
            defer { pending.removeAll() }
            guard hasOwnProse(pending) else { return }
            let title = pending.compactMap { $0 as? XMLElement }
                .first { local($0) == "title" }
                .flatMap(titleText)
            _ = addSource(title ?? L10n.text("Начало"), pending)
        }
        for node in mainBody.children ?? [] {
            if let element = node as? XMLElement, local(element) == "section" {
                flushPending()
                _ = addSections(element)
            } else {
                pending.append(node)
            }
        }
        flushPending()
        guard !sources.isEmpty else {
            throw InkdeckError.message(L10n.text("В FB2 не найдено разделов для чтения."))
        }
        guard sources.count <= 4_096 else { throw InkdeckError.message(L10n.text("В FB2 слишком много разделов.")) }

        if let notesBody, hasOwnProse(notesBody.children ?? []) {
            sources.append(Source(title: L10n.text("Примечания"), nodes: notesBody.children ?? [], file: "notes.html"))
        }

        if let bodyID = mainBody.attribute(forName: "id")?.stringValue, !bodyID.isEmpty,
           let first = sources.first?.file, idToFile[bodyID] == nil {
            idToFile[bodyID] = first
        }
        for source in sources {
            for node in source.nodes {
                collectIDs(node, into: &idToFile, file: source.file)
            }
        }

        var htmlBudget = 64_000_000
        for source in sources {
            let body = render(source.nodes, currentFile: source.file, idToFile: idToFile,
                              images: images.paths, depth: 0)
            let html = page(title: source.title, body: body)
            let content = Data(html.utf8)
            guard content.count <= min(htmlBudget, 24_000_000) else {
                throw InkdeckError.message(L10n.text("Текст FB2 превышает допустимый объём."))
            }
            htmlBudget -= content.count
            try content.write(to: pages.appendingPathComponent(source.file), options: .atomic)
        }

        return Contents(title: title, author: author, year: year, cover: cover,
                        chapters: sources.map { Chapter(path: $0.file, title: $0.title) })
    }

    private static func normalizedXML(_ data: Data) -> Data {
        let root = Data("<FictionBook".utf8)
        guard let start = data.range(of: root) else { return data }
        var quote: UInt8?
        var close: Int?
        var index = start.upperBound
        let limit = min(data.count, index + 16_384)
        while index < limit {
            let byte = data[index]
            if let current = quote {
                if byte == current { quote = nil }
            } else if byte == 0x22 || byte == 0x27 {
                quote = byte
            } else if byte == 0x3E {
                close = index
                break
            }
            index += 1
        }
        guard let close else { return data }
        let tag = data[start.lowerBound..<close]
        var additions = ""
        if tag.range(of: Data("xmlns:l".utf8)) == nil {
            additions += " xmlns:l=\"http://www.w3.org/1999/xlink\""
        }
        if tag.range(of: Data("xmlns:xlink".utf8)) == nil {
            additions += " xmlns:xlink=\"http://www.w3.org/1999/xlink\""
        }
        guard !additions.isEmpty else { return data }
        var result = data
        let insertion = close > 0 && data[close - 1] == 0x2F ? close - 1 : close
        result.insert(contentsOf: additions.utf8, at: insertion)
        return result
    }

    private static func authors(in titleInfo: XMLElement?) -> String? {        guard let titleInfo else { return nil }
        var seen = Set<String>()
        let names = children(titleInfo, named: "author").compactMap { author -> String? in
            let parts = ["first-name", "middle-name", "last-name"]
                .compactMap { child(author, $0).flatMap { clean($0.stringValue) } }
            let name = clean(parts.joined(separator: " "))
                ?? child(author, "nickname").flatMap { clean($0.stringValue) }
            guard let name, seen.insert(name).inserted else { return nil }
            return name
        }
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    private static func year(in date: XMLElement?) -> String? {
        guard let date else { return nil }
        let value = date.attribute(forName: "value")?.stringValue ?? date.stringValue
        guard let value, let range = value.range(of: #"\b[0-9]{4}\b"#, options: .regularExpression) else {
            return nil
        }
        return String(value[range])
    }

    private static func extractImages(_ root: XMLElement,
                                      into directory: URL) throws -> (paths: [String: String], urls: [String: URL]) {
        var paths: [String: String] = [:]
        var urls: [String: URL] = [:]
        var total = 0
        var index = 0
        for binary in children(root, named: "binary") {
            guard index < 500, let id = binary.attribute(forName: "id")?.stringValue,
                  !id.isEmpty, paths[id] == nil else { continue }
            guard let data = Data(base64Encoded: binary.stringValue ?? "", options: .ignoreUnknownCharacters),
                  !data.isEmpty, data.count <= 30_000_000, total + data.count <= 250_000_000 else { continue }
            total += data.count
            let mime = binary.attribute(forName: "content-type")?.stringValue ?? ""
            let ext = imageExtension(mime: mime, data: data, id: id)
            let name = "\(index)-\(safeName(id)).\(ext)"
            index += 1
            let url = directory.appendingPathComponent(name)
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                continue
            }
            paths[id] = "images/\(name)"
            urls[id] = url
        }
        return (paths, urls)
    }

    private static func render(_ nodes: [XMLNode], currentFile: String, idToFile: [String: String],
                               images: [String: String], depth: Int) -> String {
        nodes.map { node in
            guard let element = node as? XMLElement else {
                return node.kind == .text ? escape(node.stringValue ?? "") : ""
            }
            return render(element, currentFile: currentFile, idToFile: idToFile,
                          images: images, depth: depth)
        }.joined()
    }

    private static func render(_ element: XMLElement, currentFile: String, idToFile: [String: String],
                               images: [String: String], depth: Int) -> String {
        let name = local(element)
        let content = element.children ?? []
        switch name {
        case "section":
            let id = element.attribute(forName: "id")?.stringValue
            let attribute = id.map { " id=\"\(escapeAttribute($0))\"" } ?? ""
            return "<section\(attribute)>\(render(content, currentFile: currentFile, idToFile: idToFile, images: images, depth: depth + 1))</section>"
        case "title":
            let tag = depth <= 0 ? "h1" : depth == 1 ? "h2" : "h3"
            return "<\(tag) class=\"fb2-title\">\(escape(clean(element.stringValue) ?? ""))</\(tag)>"
        case "subtitle":
            return "<h3 class=\"fb2-subtitle\">\(inline(content, currentFile: currentFile, idToFile: idToFile, images: images))</h3>"
        case "p":
            let body = inline(content, currentFile: currentFile, idToFile: idToFile, images: images)
            return body.isEmpty ? "<p class=\"empty-line\">&nbsp;</p>" : "<p>\(body)</p>"
        case "empty-line":
            return "<p class=\"empty-line\">&nbsp;</p>"
        case "epigraph":
            return "<blockquote class=\"epigraph\">\(render(content, currentFile: currentFile, idToFile: idToFile, images: images, depth: depth))</blockquote>"
        case "cite":
            return "<blockquote class=\"cite\">\(render(content, currentFile: currentFile, idToFile: idToFile, images: images, depth: depth))</blockquote>"
        case "text-author":
            return "<p class=\"text-author\">\(inline(content, currentFile: currentFile, idToFile: idToFile, images: images))</p>"
        case "poem":
            return "<div class=\"poem\">\(render(content, currentFile: currentFile, idToFile: idToFile, images: images, depth: depth))</div>"
        case "stanza":
            return "<div class=\"stanza\">\(render(content, currentFile: currentFile, idToFile: idToFile, images: images, depth: depth))</div>"
        case "v":
            return "<p class=\"verse\">\(inline(content, currentFile: currentFile, idToFile: idToFile, images: images))</p>"
        case "date":
            return "<p class=\"date\">\(inline(content, currentFile: currentFile, idToFile: idToFile, images: images))</p>"
        case "table":
            return "<table>\(render(content, currentFile: currentFile, idToFile: idToFile, images: images, depth: depth))</table>"
        case "tr":
            return "<tr>\(render(content, currentFile: currentFile, idToFile: idToFile, images: images, depth: depth))</tr>"
        case "td", "th":
            return "<\(name)>\(render(content, currentFile: currentFile, idToFile: idToFile, images: images, depth: depth))</\(name)>"
        case "annotation":
            return "<div class=\"annotation\">\(render(content, currentFile: currentFile, idToFile: idToFile, images: images, depth: depth))</div>"
        case "image":
            guard let value = href(element), let id = imageID(value), let source = images[id] else { return "" }
            return "<img src=\"\(escapeAttribute(source))\" alt=\"\">"
        case "body":
            return render(content, currentFile: currentFile, idToFile: idToFile, images: images, depth: depth)
        case "binary", "script", "style":
            return ""
        default:
            return inline(content, currentFile: currentFile, idToFile: idToFile, images: images)
        }
    }

    private static func inline(_ nodes: [XMLNode], currentFile: String, idToFile: [String: String],
                               images: [String: String]) -> String {
        nodes.map { node in
            guard let element = node as? XMLElement else {
                return node.kind == .text ? escape(node.stringValue ?? "") : ""
            }
            let content = element.children ?? []
            switch local(element) {
            case "emphasis":
                return "<em>\(inline(content, currentFile: currentFile, idToFile: idToFile, images: images))</em>"
            case "strong":
                return "<strong>\(inline(content, currentFile: currentFile, idToFile: idToFile, images: images))</strong>"
            case "strikethrough":
                return "<s>\(inline(content, currentFile: currentFile, idToFile: idToFile, images: images))</s>"
            case "code":
                return "<code>\(inline(content, currentFile: currentFile, idToFile: idToFile, images: images))</code>"
            case "sup":
                return "<sup>\(inline(content, currentFile: currentFile, idToFile: idToFile, images: images))</sup>"
            case "sub":
                return "<sub>\(inline(content, currentFile: currentFile, idToFile: idToFile, images: images))</sub>"
            case "a":
                let text = inline(content, currentFile: currentFile, idToFile: idToFile, images: images)
                guard let value = href(element),
                      let target = linkTarget(value, currentFile: currentFile, idToFile: idToFile) else {
                    return "<span>\(text)</span>"
                }
                return "<a href=\"\(escapeAttribute(target))\">\(text)</a>"
            case "image":
                guard let value = href(element), let id = imageID(value), let source = images[id] else { return "" }
                return "<img src=\"\(escapeAttribute(source))\" alt=\"\">"
            case "p":
                return inline(content, currentFile: currentFile, idToFile: idToFile, images: images) + "<br>"
            case "empty-line":
                return "<br>"
            case "script", "style", "binary":
                return ""
            default:
                return inline(content, currentFile: currentFile, idToFile: idToFile, images: images)
            }
        }.joined()
    }

    private static func collectIDs(_ node: XMLNode, into map: inout [String: String], file: String) {
        guard let element = node as? XMLElement else { return }
        if let id = element.attribute(forName: "id")?.stringValue, !id.isEmpty, map[id] == nil {
            map[id] = file
        }
        for child in element.children ?? [] {
            collectIDs(child, into: &map, file: file)
        }
    }

    private static func rewrite(_ href: String, currentFile: String, idToFile: [String: String]) -> String {
        guard href.hasPrefix("#") else { return href }
        let id = String(href.dropFirst())
        guard let file = idToFile[id], file != currentFile else { return href }
        return "\(file)#\(id)"
    }

    private static func linkTarget(_ value: String, currentFile: String,
                                   idToFile: [String: String]) -> String? {
        let target = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, !target.hasPrefix("/"), !target.hasPrefix("//"),
              !target.contains("\\") else { return nil }
        let lowered = target.lowercased()
        guard !lowered.contains("%2e"), !lowered.contains("%2f"), !lowered.contains("%5c") else {
            return nil
        }
        if target.hasPrefix("#") {
            return rewrite(target, currentFile: currentFile, idToFile: idToFile)
        }
        if let components = URLComponents(string: target), let scheme = components.scheme?.lowercased() {
            return ["http", "https", "mailto"].contains(scheme) ? target : nil
        }
        let path = target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            .first.map(String.init) ?? target
        guard !path.split(separator: "/", omittingEmptySubsequences: false).contains("..") else {
            return nil
        }
        return rewrite(target, currentFile: currentFile, idToFile: idToFile)
    }

    private static func page(title: String, body: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="ru">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escape(title))</title>
        <style>
          body { margin: 0; }
          .fb2-title { font-weight: 600; line-height: 1.2; margin: 1.7em 0 .8em; }
          h1.fb2-title { font-size: 1.55em; }
          h2.fb2-title { font-size: 1.32em; }
          h3.fb2-title, .fb2-subtitle { font-size: 1.12em; margin: 1.5em 0 .6em; }
          p { margin: 0 0 .8em; text-indent: 1.1em; }
          .empty-line { height: .8em; margin: 0; }
          .epigraph, .cite { margin: 1.4em 2.1em; }
          .epigraph p, .cite p, .annotation p, .text-author, .verse, .date { text-indent: 0; }
          .epigraph { font-style: italic; }
          .epigraph .text-author, .text-author { font-style: normal; text-align: right; }
          .poem { margin: 1.4em 0 1.4em 1.8em; }
          .stanza { margin: 1em 0; }
          .verse { margin: 0; }
          .date { text-align: right; }
          .annotation { border-left: 2px solid #b8b8b8; margin: 1.4em 0; padding: .1em 0 .1em 1em; color: #444; }
          table { border-collapse: collapse; margin: 1em 0; width: 100%; }
          td, th { border: 1px solid #999; padding: .35em .5em; vertical-align: top; }
          img { max-width: 100%; height: auto; }
        </style>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    private static func child(_ element: XMLElement, _ name: String) -> XMLElement? {
        children(element, named: name).first
    }

    private static func children(_ element: XMLElement, named name: String) -> [XMLElement] {
        (element.children ?? []).compactMap { $0 as? XMLElement }.filter { local($0) == name }
    }

    private static func local(_ element: XMLElement) -> String {
        element.localName ?? element.name ?? ""
    }

    private static func href(_ element: XMLElement) -> String? {
        element.attribute(forName: "l:href")?.stringValue
            ?? element.attribute(forName: "xlink:href")?.stringValue
            ?? element.attribute(forLocalName: "href", uri: "http://www.w3.org/1999/xlink")?.stringValue
            ?? element.attribute(forName: "href")?.stringValue
    }

    private static func imageID(_ href: String) -> String? {
        let value = href.hasPrefix("#") ? String(href.dropFirst()) : href
        return value.isEmpty ? nil : value
    }

    private static func titleText(_ element: XMLElement) -> String? {
        let title = local(element) == "title" ? element : child(element, "title")
        guard let title else { return nil }
        let paragraphs = children(title, named: "p").compactMap { clean($0.stringValue) }
        return clean(paragraphs.isEmpty ? title.stringValue : paragraphs.joined(separator: " "))
    }

    private static func hasOwnProse(_ nodes: [XMLNode]) -> Bool {
        nodes.contains { node in
            guard let element = node as? XMLElement else {
                return clean(node.stringValue) != nil
            }
            let name = local(element)
            if name == "title" || name == "empty-line" { return false }
            if name == "image" || !children(element, named: "image").isEmpty { return true }
            return clean(element.stringValue) != nil
        }
    }

    private static func displayTitle(_ title: String) -> String {
        let value = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return value.count > 90 ? String(value.prefix(90)) + "…" : value
    }

    private static func clean(_ string: String?) -> String? {
        guard let string else { return nil }
        let value = string.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return value.isEmpty ? nil : value
    }

    private static func imageExtension(mime: String, data: Data, id: String) -> String {
        switch mime.lowercased() {
        case "image/jpeg", "image/jpg": return "jpg"
        case "image/png": return "png"
        case "image/gif": return "gif"
        case "image/webp": return "webp"
        case "image/svg+xml": return "svg"
        default: break
        }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if data.starts(with: [0xFF, 0xD8]) { return "jpg" }
        if data.starts(with: Array("GIF8".utf8)) { return "gif" }
        if data.count > 12, data.starts(with: Array("RIFF".utf8)),
           data[8..<12].elementsEqual(Array("WEBP".utf8)) { return "webp" }
        let ext = URL(fileURLWithPath: id).pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "gif", "webp", "svg"].contains(ext)
            ? (ext == "jpeg" ? "jpg" : ext) : "png"
    }

    private static func safeName(_ id: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let name = String(id.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }).prefix(64)
        return name.isEmpty ? "image" : String(name)
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func escapeAttribute(_ text: String) -> String {
        escape(text).replacingOccurrences(of: "\"", with: "&quot;")
    }
}
