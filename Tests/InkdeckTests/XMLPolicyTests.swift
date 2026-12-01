import Foundation
import Testing
@testable import Inkdeck

@Suite struct XMLPolicyTests {
    @Test func acceptsNormalXMLAndPredefinedEntities() throws {
        try BookXMLPolicy.inspect(Data("<book><p>A &amp; B &#169;</p></book>".utf8))
    }

    @Test func acceptsDoctypeWithoutLoadingIt() throws {
        try BookXMLPolicy.inspect(Data(
            "<!DOCTYPE package SYSTEM \"http://example.invalid/package.dtd\"><package/>".utf8
        ))
    }

    @Test func rejectsEntityReferences() {
        let xml = """
        <!DOCTYPE FictionBook [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
        <FictionBook><body><section><p>&xxe;</p></section></body></FictionBook>
        """
        expectThrowsMessage(containing: "XML") { try BookXMLPolicy.inspect(Data(xml.utf8)) }
    }

    @Test func rejectsDeeplyNestedXML() {
        let depth = 90
        let xml = String(repeating: "<a>", count: depth) + "x" +
            String(repeating: "</a>", count: depth)
        expectThrowsMessage(containing: "сложна") { try BookXMLPolicy.inspect(Data(xml.utf8)) }
    }

    @Test func acceptsWindows1251XML() throws {
        let source = "<?xml version=\"1.0\" encoding=\"windows-1251\"?><book><p>Привет</p></book>"
        let data = try #require(source.data(using: .windowsCP1251))
        try BookXMLPolicy.inspect(data)
    }

    @Test func acceptsFB2WithXLinkNamespace() throws {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <FictionBook xmlns:l="http://www.w3.org/1999/xlink">
          <body><section><p>Текст</p></section></body>
        </FictionBook>
        """
        try BookXMLPolicy.inspect(Data(xml.utf8))
    }
}
