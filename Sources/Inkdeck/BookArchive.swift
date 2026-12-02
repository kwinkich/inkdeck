import Foundation
import ZIPFoundation

struct BookArchive {
    private(set) var remaining: Int

    init(maximumOutput: Int) {
        remaining = maximumOutput
    }

    static func components(of path: String) -> [String]? {
        guard !path.hasPrefix("/"), !path.contains("\\"), !path.utf8.contains(0) else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count <= 64,
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
        return parts.map(String.init)
    }

    mutating func extract(_ entry: Entry, from archive: Archive, to target: URL, entryLimit: Int) throws {
        let budget = min(remaining, entryLimit)
        guard entry.uncompressedSize <= UInt64(budget) else { throw Self.tooLarge }
        let fm = FileManager.default
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard !fm.fileExists(atPath: target.path),
              fm.createFile(atPath: target.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw InkdeckError.message(L10n.text("В архиве есть недопустимый или повторяющийся путь."))
        }
        let file = try FileHandle(forWritingTo: target)
        defer { try? file.close() }
        var written = 0
        let checksum = try archive.extract(entry) { chunk in
            // Validate actual output before writing it, independently of the ZIP headers.
            guard chunk.count <= budget - written,
                  UInt64(chunk.count) <= entry.uncompressedSize - UInt64(written) else { throw Self.tooLarge }
            try file.write(contentsOf: chunk)
            written += chunk.count
        }
        guard UInt64(written) == entry.uncompressedSize, checksum == entry.checksum else {
            throw InkdeckError.message(L10n.text("Архив книги повреждён."))
        }
        remaining -= written
    }

    static var tooLarge: InkdeckError { .message(L10n.text("Архив книги превышает допустимый объём распаковки.")) }
}
