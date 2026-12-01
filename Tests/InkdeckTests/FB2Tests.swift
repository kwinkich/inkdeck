import Foundation
import Testing
@testable import Inkdeck

@Suite struct FB2Tests {
    @Test func importsFixture() throws {
        let temporary = try TemporaryDirectory()
        let pages = temporary.file("pages")
        let contents = try FB2Importer.unpack(TestFiles.fixture("sample.fb2"),
                                              into: pages, bookDirectory: temporary.url)
        #expect(contents.chapters.count == 6)
        #expect(!contents.chapters.isEmpty)
        for chapter in contents.chapters {
            let file = pages.appendingPathComponent(chapter.path)
            #expect(FileManager.default.isReadableFile(atPath: file.path))
            let html = try String(contentsOf: file, encoding: .utf8)
            #expect(!html.contains("<script"))
        }
    }

    @Test func escapesMarkupAndRejectsJavascriptLinks() throws {
        let temporary = try TemporaryDirectory()
        let source = temporary.file("book.fb2")
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <FictionBook xmlns:l="http://www.w3.org/1999/xlink">
          <description><title-info><book-title>X</book-title></title-info></description>
          <body>
            <section>
              <p>&lt;script&gt;alert(1)&lt;/script&gt;</p>
              <p><a l:href="javascript:alert(1)">link</a></p>
            </section>
          </body>
        </FictionBook>
        """
        try Data(xml.utf8).write(to: source)
        let pages = temporary.file("pages")
        let contents = try FB2Importer.unpack(source, into: pages, bookDirectory: temporary.url)
        let html = try String(contentsOf: pages.appendingPathComponent(contents.chapters[0].path),
                              encoding: .utf8)
        #expect(!html.contains("<script>alert"))
        #expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
        #expect(html.contains("<span>link</span>"))
        #expect(!html.contains("javascript:"))
    }

    @Test func rejectsEntityReferences() throws {
        let temporary = try TemporaryDirectory()
        let source = temporary.file("xxe.fb2")
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <!DOCTYPE FictionBook [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
        <FictionBook><body><section><p>&xxe;</p></section></body></FictionBook>
        """
        try Data(xml.utf8).write(to: source)
        expectThrowsMessage(containing: "XML") {
            try FB2Importer.unpack(source, into: temporary.file("pages"),
                                   bookDirectory: temporary.url)
        }
    }

    @Test func addsMissingXLinkNamespace() throws {
        let temporary = try TemporaryDirectory()
        let source = temporary.file("links.fb2")
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <FictionBook>
          <body><section id="one"><p><a l:href="#one">self</a></p></section></body>
        </FictionBook>
        """
        try Data(xml.utf8).write(to: source)
        let contents = try FB2Importer.unpack(source, into: temporary.file("pages"),
                                              bookDirectory: temporary.url)
        #expect(contents.chapters.count == 1)
    }

    @Test func rejectsDeeplyNestedDocument() throws {
        let temporary = try TemporaryDirectory()
        let source = temporary.file("deep.fb2")
        let depth = 90
        let xml = "<FictionBook><body><section><p>" + String(repeating: "<a>", count: depth) +
            "x" + String(repeating: "</a>", count: depth) + "</p></section></body></FictionBook>"
        try Data(xml.utf8).write(to: source)
        expectThrowsMessage(containing: "сложна") {
            try FB2Importer.unpack(source, into: temporary.file("pages"),
                                   bookDirectory: temporary.url)
        }
    }
}
