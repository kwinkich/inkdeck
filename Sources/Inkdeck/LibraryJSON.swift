import Foundation

struct LibraryJSON<Value: Codable> {
    let url: URL
    var validate: (Value) -> Bool = { _ in true }

    var backup: URL { url.deletingPathExtension().appendingPathExtension("previous.json") }

    func load() throws -> (value: Value?, recovered: Bool) {
        let files = FileManager.default
        let hasPrimary = files.fileExists(atPath: url.path)
        let hasBackup = files.fileExists(atPath: backup.path)
        guard hasPrimary || hasBackup else { return (nil, false) }
        do {
            return (try decode(Data(contentsOf: url)), false)
        } catch {
            guard hasBackup else { throw error }
            return (try decode(Data(contentsOf: backup)), true)
        }
    }

    func save(_ value: Value) throws {
        guard validate(value) else { throw CocoaError(.coderInvalidValue) }
        let data = try JSONEncoder().encode(value)
        if FileManager.default.fileExists(atPath: url.path) {
            let previous = try Data(contentsOf: url)
            // An unreadable or damaged primary must not replace the usable backup.
            if (try? decode(previous)) != nil {
                try previous.write(to: backup, options: .atomic)
            }
        }
        try data.write(to: url, options: .atomic)
    }

    private func decode(_ data: Data) throws -> Value {
        let value = try JSONDecoder().decode(Value.self, from: data)
        guard validate(value) else { throw CocoaError(.coderInvalidValue) }
        return value
    }
}
