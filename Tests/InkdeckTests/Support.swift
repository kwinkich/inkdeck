import Foundation
import Testing
import ZIPFoundation

enum TestFiles {
    static var directory: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    }

    static func fixture(_ name: String) -> URL {
        let path = name as NSString
        guard let url = Bundle.module.url(forResource: path.deletingPathExtension,
                                          withExtension: path.pathExtension,
                                          subdirectory: "Fixtures") else {
            fatalError("Нет тестового файла \(name)")
        }
        return url
    }
}

final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdeck-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func file(_ name: String) -> URL {
        url.appendingPathComponent(name)
    }
}

struct ArchiveEntry {
    let path: String
    let data: Data
    let method: CompressionMethod

    init(_ path: String, _ data: Data, method: CompressionMethod = .deflate) {
        self.path = path
        self.data = data
        self.method = method
    }

    init(_ path: String, _ text: String, method: CompressionMethod = .deflate) {
        self.init(path, Data(text.utf8), method: method)
    }
}

func makeArchive(at url: URL, entries: [ArchiveEntry]) throws {
    let archive = try Archive(url: url, accessMode: .create)
    for entry in entries {
        try archive.addEntry(with: entry.path, type: .file,
                             uncompressedSize: Int64(entry.data.count),
                             compressionMethod: entry.method) { position, size in
            let start = Int(position)
            let end = min(start + size, entry.data.count)
            return entry.data.subdata(in: start..<end)
        }
    }
}

/// Rewrites the advertised uncompressed size in both the local header and the
/// central directory so tests can simulate a lying ZIP header.
func patchArchiveUncompressedSize(_ data: Data, to size: UInt32) -> Data {
    var result = data
    let signatures: [(UInt32, Int)] = [(0x04034b50, 18), (0x02014b50, 24)]
    for (signature, offset) in signatures {
        let needle = withUnsafeBytes(of: signature.littleEndian) { Array($0) }
        var search = result.startIndex
        while search < result.endIndex,
              let range = result.range(of: Data(needle), in: search..<result.endIndex) {
            let field = range.lowerBound + offset
            guard field + 4 <= result.endIndex else { break }
            result.replaceSubrange(field..<(field + 4),
                                   with: withUnsafeBytes(of: size.littleEndian) { Array($0) })
            search = field + 4
        }
    }
    return result
}

func expectThrowsMessage<T>(containing fragment: String, _ body: () throws -> T) {
    let error = #expect(throws: (any Error).self) { try body() }
    #expect(error?.localizedDescription.localizedCaseInsensitiveContains(fragment) == true,
            "Ожидалось «\(fragment)», получено «\(error?.localizedDescription ?? "нет ошибки")»")
}
