import SwiftUI

enum PaperTheme: String, CaseIterable, Identifiable {
    case light, night

    static let storageKey = "readerPaperTheme"

    var id: Self { self }
    var title: String { self == .night ? L10n.text("Ночная бумага") : L10n.text("Светлая бумага") }
    var pageColor: Color { self == .night ? Color(white: 0.102) : DeckColor.paper }
}
