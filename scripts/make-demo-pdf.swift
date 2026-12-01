import AppKit
import CoreGraphics
import Foundation
import PDFKit

struct Payload: Decodable {
    struct Page: Decodable {
        let heading: String
        let paragraphs: [String]
    }
    let title: String
    let author: String
    let year: String
    let pages: [Page]
}

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: make-demo-pdf.swift <config.json> <out.pdf>\n".utf8))
    exit(2)
}

let input = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let payload = try JSONDecoder().decode(Payload.self, from: Data(contentsOf: input))

let pageSize = CGSize(width: 420, height: 595)
let margin: CGFloat = 44
let textWidth = pageSize.width - margin * 2
let bodyFont = NSFont(name: "Georgia", size: 11.5) ?? NSFont.systemFont(ofSize: 11.5)
let headingFont = NSFont(name: "Georgia-Bold", size: 15) ?? NSFont.boldSystemFont(ofSize: 15)
let titleFont = NSFont(name: "Georgia-Bold", size: 26) ?? NSFont.boldSystemFont(ofSize: 26)
let metaFont = NSFont.monospacedSystemFont(ofSize: 9, weight: .medium)

let paragraph = NSMutableParagraphStyle()
paragraph.lineSpacing = 2.4
paragraph.paragraphSpacing = 7
paragraph.alignment = .justified
paragraph.hyphenationFactor = 0.9

let bodyAttributes: [NSAttributedString.Key: Any] = [
    .font: bodyFont,
    .foregroundColor: NSColor(calibratedWhite: 0.12, alpha: 1),
    .paragraphStyle: paragraph
]
let headingAttributes: [NSAttributedString.Key: Any] = [
    .font: headingFont,
    .foregroundColor: NSColor(calibratedWhite: 0.08, alpha: 1),
    .paragraphStyle: paragraph
]
let metaAttributes: [NSAttributedString.Key: Any] = [
    .font: metaFont,
    .foregroundColor: NSColor(calibratedWhite: 0.42, alpha: 1)
]

var mediaBox = CGRect(origin: .zero, size: pageSize)
let documentInfo: [CFString: Any] = [
    kCGPDFContextTitle: payload.title,
    kCGPDFContextAuthor: payload.author,
    kCGPDFContextCreator: "Inkdeck demo library"
]
guard let consumer = CGDataConsumer(url: output as CFURL),
      let context = CGContext(consumer: consumer, mediaBox: &mediaBox, documentInfo as CFDictionary) else {
    fatalError("cannot create PDF context")
}

func beginPage() {
    context.beginPDFPage(nil)
    context.saveGState()
    context.translateBy(x: 0, y: pageSize.height)
    context.scaleBy(x: 1, y: -1)
    let graphics = NSGraphicsContext(cgContext: context, flipped: true)
    NSGraphicsContext.current = graphics
}

func endPage() {
    NSGraphicsContext.current = nil
    context.restoreGState()
    context.endPDFPage()
}

func height(of text: String, attributes: [NSAttributedString.Key: Any], width: CGFloat) -> CGFloat {
    NSAttributedString(string: text, attributes: attributes)
        .boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                      options: [.usesLineFragmentOrigin, .usesFontLeading])
        .height
}

func draw(_ text: String, attributes: [NSAttributedString.Key: Any], x: CGFloat, y: CGFloat, width: CGFloat) {
    let string = NSAttributedString(string: text, attributes: attributes)
    let box = string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                  options: [.usesLineFragmentOrigin, .usesFontLeading])
    string.draw(with: NSRect(x: x, y: y, width: width, height: box.height),
                options: [.usesLineFragmentOrigin, .usesFontLeading])
}

// Title page.
beginPage()
let titleHeight = height(of: payload.title, attributes: [
    .font: titleFont, .paragraphStyle: paragraph
], width: textWidth)
draw(payload.title, attributes: [
    .font: titleFont,
    .foregroundColor: NSColor(calibratedWhite: 0.06, alpha: 1),
    .paragraphStyle: paragraph
], x: margin, y: 150, width: textWidth)
draw(payload.author, attributes: [
    .font: NSFont(name: "Georgia", size: 14) ?? NSFont.systemFont(ofSize: 14),
    .foregroundColor: NSColor(calibratedWhite: 0.28, alpha: 1),
    .paragraphStyle: paragraph
], x: margin, y: 150 + titleHeight + 14, width: textWidth)
draw(payload.year, attributes: metaAttributes, x: margin, y: 150 + titleHeight + 42, width: textWidth)
draw("INKDECK · ДЕМОНСТРАЦИОННАЯ КНИГА", attributes: metaAttributes,
     x: margin, y: pageSize.height - margin - 12, width: textWidth)
endPage()

// Body pages.
for section in payload.pages {
    beginPage()
    var y: CGFloat = margin
    draw(section.heading, attributes: headingAttributes, x: margin, y: y, width: textWidth)
    y += height(of: section.heading, attributes: headingAttributes, width: textWidth) + 12
    for text in section.paragraphs {
        let block = height(of: text, attributes: bodyAttributes, width: textWidth)
        if y + block > pageSize.height - margin - 18 {
            endPage()
            beginPage()
            y = margin
        }
        draw(text, attributes: bodyAttributes, x: margin, y: y, width: textWidth)
        y += block + 4
    }
    draw("\(payload.title) · \(payload.author)", attributes: metaAttributes,
         x: margin, y: pageSize.height - margin - 12, width: textWidth)
    endPage()
}

context.closePDF()

// PDFKit writes the document attributes the reader shows on the shelf.
if let document = PDFDocument(url: output) {
    let year = Int(payload.year) ?? 2026
    let date = DateComponents(calendar: Calendar(identifier: .gregorian),
                              year: year, month: 1, day: 1).date ?? Date()
    document.documentAttributes = [
        PDFDocumentAttribute.titleAttribute: payload.title,
        PDFDocumentAttribute.authorAttribute: payload.author,
        PDFDocumentAttribute.creationDateAttribute: date
    ]
    document.write(to: output)
}
print("made \(output.path)")
