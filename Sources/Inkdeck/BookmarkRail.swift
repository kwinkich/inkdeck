import SwiftUI

struct BookmarkRail: View {
    let book: Book
    let bookmarks: [ReaderBookmark]
    let toggle: () -> Void
    let open: (ReaderBookmark) -> Void
    let remove: (ReaderBookmark) -> Void

    static func group(_ bookmarks: [ReaderBookmark], units: Int, rows: Int) -> [Int: [ReaderBookmark]] {
        guard rows > 0 else { return [:] }
        return Dictionary(grouping: bookmarks.sorted {
            ($0.position.unit, $0.position.unitProgress) < ($1.position.unit, $1.position.unitProgress)
        }) {
            Int(($0.position.fraction(in: units) * Double(rows - 1)).rounded())
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let top = 36.0
            let height = max(0, geometry.size.height - top - 11)
            let rows = max(1, Int(height / 21) + 1)
            let groups = Self.group(bookmarks, units: book.units, rows: rows)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(DeckColor.rule)
                    .frame(width: 1, height: height)
                    .position(x: 4, y: top + height / 2)
                    .accessibilityHidden(true)
                Button(action: toggle) { badge("+") }
                    .buttonStyle(.plain)
                    .help(L10n.text("Поставить или убрать закладку (B)"))
                    .accessibilityLabel(L10n.text("Поставить или убрать закладку"))
                    .position(x: geometry.size.width / 2, y: 13)
                ForEach(groups.keys.sorted(), id: \.self) { row in
                    if let marks = groups[row], let first = marks.first {
                        tab(first, marks: marks)
                            .position(x: geometry.size.width / 2,
                                      y: top + (rows == 1 ? height / 2 : height * Double(row) / Double(rows - 1)))
                    }
                }
            }
        }
        .frame(width: 29)
        .background(DeckColor.panel)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.text("Закладки"))
    }

    @ViewBuilder
    private func tab(_ first: ReaderBookmark, marks: [ReaderBookmark]) -> some View {
        if marks.count == 1 {
            Button { open(first) } label: { badge("[>") }
                .buttonStyle(.plain)
                .help(caption(first))
                .accessibilityLabel(L10n.text("Закладка: %@", String(describing: caption(first))))
                .contextMenu { Button(L10n.text("Убрать закладку")) { remove(first) } }
        } else {
            Menu {
                ForEach(marks) { mark in Button(caption(mark)) { open(mark) } }
                Divider()
                Menu(L10n.text("Убрать закладку")) {
                    ForEach(marks) { mark in Button(caption(mark)) { remove(mark) } }
                }
            } label: { badge("[>+") }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28, height: 17)
            .help(L10n.text("Закладок рядом: %@", String(describing: marks.count)))
            .accessibilityLabel(L10n.text("Закладок рядом: %@", String(describing: marks.count)))
        }
    }

    private func badge(_ glyph: String) -> some View {
        Text(glyph)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(DeckColor.type)
            .frame(width: 24, height: 16)
            .background(DeckColor.ink)
            .overlay(Rectangle().strokeBorder(DeckColor.rule))
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }

    private func caption(_ bookmark: ReaderBookmark) -> String {
        let label = book.label(for: bookmark.position)
        return bookmark.excerpt.isEmpty ? label : "\(label) — \(bookmark.excerpt)"
    }
}
