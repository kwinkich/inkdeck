import Foundation

enum AppLanguage: String {
    case russian = "ru"
    case english = "en"

    static let storageKey = "inkdeckInterfaceLanguage"
}

enum L10n {
    static func text(_ russian: String, _ arguments: String...) -> String {
        let isEnglish = UserDefaults.standard.string(forKey: AppLanguage.storageKey) == AppLanguage.english.rawValue
        let template = isEnglish ? (english[russian] ?? russian) : russian
        guard !arguments.isEmpty else { return template }

        // Only %@ is a placeholder; literal percent signs stay literal.
        let parts = template.components(separatedBy: "%@")
        guard parts.count == arguments.count + 1 else { return template }
        return zip(parts, arguments).map { $0 + $1 }.joined() + parts[arguments.count]
    }
}
