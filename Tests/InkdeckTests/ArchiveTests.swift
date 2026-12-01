import Foundation
import Testing
import ZIPFoundation
@testable import Inkdeck

@Suite struct ArchiveTests {
    @Test func rejectsUnsafeEntryPaths() {
        #expect(BookArchive.components(of: "META-INF/container.xml") ==
            ["META-INF", "container.xml"])
        #expect(BookArchive.components(of: "/etc/passwd") == nil)
        #expect(BookArchive.components(of: "../escape") == nil)
        #expect(BookArchive.components(of: "a/../../escape") == nil)
        #expect(BookArchive.components(of: "a//b") == nil)
        #expect(BookArchive.components(of: "a/./b") == nil)
        #expect(BookArchive.components(of: "a\\b") == nil)
        #expect(BookArchive.components(of: "a/\0b") == nil)
        #expect(BookArchive.components(of: String(repeating: "a/", count: 65) + "b") == nil)
    }

    @Test func extractsEntryAndAccountsForBytes() throws {
        let temporary = try TemporaryDirectory()
        let archiveURL = temporary.file("book.epub")
        let content = Data(repeating: 0x41, count: 4_096)
        try makeArchive(at: archiveURL, entries: [ArchiveEntry("META-INF/container.xml", content)])

        let archive = try Archive(url: archiveURL, accessMode: .read)
        let entry = try #require(archive["META-INF/container.xml"])
        var budget = BookArchive(maximumOutput: 10_000)
        let output = temporary.file("out/META-INF/container.xml")
        try budget.extract(entry, from: archive, to: output, entryLimit: 10_000)
        #expect(try Data(contentsOf: output) == content)
    }

    @Test func wholeArchiveBudgetStopsSecondEntry() throws {
        let temporary = try TemporaryDirectory()
        let archiveURL = temporary.file("book.epub")
        try makeArchive(at: archiveURL, entries: [
            ArchiveEntry("a", Data(repeating: 1, count: 10)),
            ArchiveEntry("b", Data(repeating: 2, count: 10))
        ])
        let archive = try Archive(url: archiveURL, accessMode: .read)
        var budget = BookArchive(maximumOutput: 15)

        let first = try #require(archive["a"])
        try budget.extract(first, from: archive, to: temporary.file("a"), entryLimit: 100)
        let second = try #require(archive["b"])
        expectThrowsMessage(containing: "объём") {
            try budget.extract(second, from: archive, to: temporary.file("b"), entryLimit: 100)
        }
    }

    @Test func perEntryLimitStopsLargeEntry() throws {
        let temporary = try TemporaryDirectory()
        let archiveURL = temporary.file("book.epub")
        try makeArchive(at: archiveURL, entries: [
            ArchiveEntry("large", Data(repeating: 0x42, count: 1_000))
        ])
        let archive = try Archive(url: archiveURL, accessMode: .read)
        let entry = try #require(archive["large"])
        var budget = BookArchive(maximumOutput: 1_000_000)
        expectThrowsMessage(containing: "объём") {
            try budget.extract(entry, from: archive, to: temporary.file("large"), entryLimit: 999)
        }
    }

    @Test func actualOutputLargerThanAdvertisedSizeIsRejected() throws {
        let temporary = try TemporaryDirectory()
        let archiveURL = temporary.file("book.epub")
        let payload = Data(repeating: 0x43, count: 1_000)
        try makeArchive(at: archiveURL, entries: [ArchiveEntry("big", payload, method: .none)])
        try patchArchiveUncompressedSize(Data(contentsOf: archiveURL), to: 10)
            .write(to: archiveURL)

        let archive = try Archive(url: archiveURL, accessMode: .read)
        let entry = try #require(archive["big"])
        #expect(entry.uncompressedSize == 10)
        var budget = BookArchive(maximumOutput: 100_000)
        expectThrowsMessage(containing: "объём") {
            try budget.extract(entry, from: archive, to: temporary.file("big"), entryLimit: 100_000)
        }
    }

    @Test func checksumMismatchIsRejected() throws {
        let temporary = try TemporaryDirectory()
        let archiveURL = temporary.file("book.epub")
        try makeArchive(at: archiveURL, entries: [ArchiveEntry("a", Data("hello".utf8), method: .none)])

        var archiveData = try Data(contentsOf: archiveURL)
        let local = try #require(archiveData.range(of: Data([0x50, 0x4B, 0x03, 0x04])))
        let nameLength = Int(archiveData[local.lowerBound + 26])
            | Int(archiveData[local.lowerBound + 27]) << 8
        let extraLength = Int(archiveData[local.lowerBound + 28])
            | Int(archiveData[local.lowerBound + 29]) << 8
        let payload = local.lowerBound + 30 + nameLength + extraLength
        archiveData[payload] = 0x78
        try archiveData.write(to: archiveURL)

        let archive = try Archive(url: archiveURL, accessMode: .read)
        let entry = try #require(archive["a"])
        var budget = BookArchive(maximumOutput: 100)
        expectThrowsMessage(containing: "повреждён") {
            try budget.extract(entry, from: archive, to: temporary.file("a"), entryLimit: 100)
        }
    }

    @Test func repeatedPathIsRejected() throws {
        let temporary = try TemporaryDirectory()
        let archiveURL = temporary.file("book.epub")
        try makeArchive(at: archiveURL, entries: [
            ArchiveEntry("same", Data("one".utf8), method: .none),
            ArchiveEntry("same", Data("two".utf8), method: .none)
        ])
        let archive = try Archive(url: archiveURL, accessMode: .read)
        let entries = archive.filter { $0.path == "same" }
        #expect(entries.count == 2)
        var budget = BookArchive(maximumOutput: 1_000)
        try budget.extract(entries[0], from: archive, to: temporary.file("same"), entryLimit: 1_000)
        expectThrowsMessage(containing: "повторяющийся") {
            try budget.extract(entries[1], from: archive, to: temporary.file("same"), entryLimit: 1_000)
        }
    }
}
