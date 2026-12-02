import Foundation
import libxml2

enum BookXMLPolicy {
    static func inspect(_ data: Data, checkElement: (xmlTextReaderPtr) throws -> Void = { _ in }) throws {
        let options = XML_PARSE_NONET.rawValue | XML_PARSE_NOERROR.rawValue | XML_PARSE_NOWARNING.rawValue
        guard let size = Int32(exactly: data.count), size > 0 else { throw invalid }
        try data.withUnsafeBytes { bytes in
            guard let reader = xmlReaderForMemory(bytes.bindMemory(to: CChar.self).baseAddress, size, nil, nil, Int32(options))
            else { throw invalid }
            defer { xmlFreeTextReader(reader) }
            // No DTD loading or entity substitution. Inspect the XML in its declared encoding.
            var nodes = 0
            while true {
                let result = xmlTextReaderRead(reader)
                if result == 0 { return }
                guard result == 1 else { throw invalid }
                let type = xmlTextReaderNodeType(reader)
                // A plain DOCTYPE is common in older EPUB packages. External DTDs are never
                // loaded (no XML_PARSE_DTDLOAD/NONET), so only entity references must be refused.
                if type == XML_READER_TYPE_ENTITY_REFERENCE.rawValue {
                    throw InkdeckError.message(L10n.text("Книга содержит неподдерживаемые объявления XML."))
                }
                nodes += 1
                guard nodes <= 650_000, xmlTextReaderDepth(reader) <= 80 else {
                    throw InkdeckError.message(L10n.text("Структура XML книги слишком сложна."))
                }
                if type == XML_READER_TYPE_ELEMENT.rawValue { try checkElement(reader) }
            }
        }
    }

    private static var invalid: InkdeckError { .message(L10n.text("Не удалось прочитать XML книги.")) }
}
