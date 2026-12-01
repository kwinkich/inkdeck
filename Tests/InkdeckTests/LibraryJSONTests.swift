import Foundation
import Testing
@testable import Inkdeck

@Suite struct LibraryJSONTests {
    @Test func saveCreatesPreviousCopyAndRecoversFromIt() throws {
        let temporary = try TemporaryDirectory()
        let url = temporary.file("library.json")
        let store = LibraryJSON<[String]>(url: url)

        let missing = try store.load()
        #expect(missing.value == nil)
        #expect(!missing.recovered)

        try store.save(["one"])
        try store.save(["one", "two"])

        let loaded = try store.load()
        #expect(loaded.value == ["one", "two"])
        #expect(!loaded.recovered)

        let backup = url.deletingPathExtension().appendingPathExtension("previous.json")
        #expect(try JSONDecoder().decode([String].self, from: Data(contentsOf: backup)) == ["one"])

        try Data("not json".utf8).write(to: url)
        let recovered = try store.load()
        #expect(recovered.recovered)
        #expect(recovered.value == ["one"])
    }

    @Test func corruptPrimaryDoesNotReplaceGoodBackup() throws {
        let temporary = try TemporaryDirectory()
        let url = temporary.file("library.json")
        let store = LibraryJSON<[String]>(url: url)
        try store.save(["good"])
        try store.save(["new"])
        try Data("broken".utf8).write(to: url)

        try store.save(["newer"])

        let backup = url.deletingPathExtension().appendingPathExtension("previous.json")
        #expect(try JSONDecoder().decode([String].self, from: Data(contentsOf: backup)) == ["good"])
        #expect(try store.load().value == ["newer"])
    }

    @Test func invalidValueIsNeverWritten() throws {
        let temporary = try TemporaryDirectory()
        let url = temporary.file("library.json")
        let store = LibraryJSON<[String]>(url: url) { !$0.isEmpty }

        #expect(throws: (any Error).self) { try store.save([]) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(!FileManager.default.fileExists(atPath:
            url.deletingPathExtension().appendingPathExtension("previous.json").path))
    }

    @Test func loadFailsWhenPrimaryAndBackupAreBothUnreadable() throws {
        let temporary = try TemporaryDirectory()
        let url = temporary.file("library.json")
        let backup = url.deletingPathExtension().appendingPathExtension("previous.json")
        try Data("primary".utf8).write(to: url)
        try Data("backup".utf8).write(to: backup)
        let store = LibraryJSON<[String]>(url: url)
        #expect(throws: (any Error).self) { try store.load() }
    }
}
