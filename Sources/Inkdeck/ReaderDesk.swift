import SwiftUI

struct ReaderDesk: View {
    let book: Book
    let notes: [ReaderNote]
    let open: (ReaderNote) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var kind: EntryKind = .all
    @State private var color: EntryColor = .all

    enum EntryKind: CaseIterable {
        case all, notes, quotes

        var title: String {
            switch self {
            case .all: L10n.text("Все")
            case .notes: L10n.text("Заметки")
            case .quotes: L10n.text("Цитаты")
            }
        }

        func includes(_ note: ReaderNote) -> Bool {
            switch self {
            case .all: true
            case .notes: !note.text.isEmpty
            case .quotes: !note.quote.isEmpty
            }
        }
    }

    enum EntryColor: Hashable {
        case all, uncolored, highlight(HighlightColor)

        var title: String {
            switch self {
            case .all: L10n.text("Все цвета")
            case .uncolored: L10n.text("Без цвета")
            case .highlight(let color): color.name
            }
        }

        func includes(_ note: ReaderNote) -> Bool {
            switch self {
            case .all: true
            case .uncolored: note.highlight == nil
            case .highlight(let color): note.highlight == color
            }
        }
    }

    var body: some View {
        let visible = notes.filter { kind.includes($0) && color.includes($0) }
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.text("Стол читателя"))
                        .font(.system(size: 23, weight: .bold, design: .monospaced))
                        .accessibilityAddTraits(.isHeader)
                    Text(book.title)
                        .foregroundStyle(DeckColor.muted)
                        .lineLimit(1)
                }
                Spacer()
                Button(L10n.text("Закрыть")) { dismiss() }
                    .buttonStyle(DeckButton())
                    .keyboardShortcut(.cancelAction)
            }
            .padding(22)

            HStack(spacing: 6) {
                ForEach(EntryKind.allCases, id: \.self) { item in
                    Button(item.title) { kind = item }
                        .buttonStyle(DeckButton(strong: kind == item))
                        .accessibilityAddTraits(kind == item ? .isSelected : [])
                }
                Spacer()
                Picker(L10n.text("Цвет выделения"), selection: $color) {
                    Text(EntryColor.all.title).tag(EntryColor.all)
                    Text(EntryColor.uncolored.title).tag(EntryColor.uncolored)
                    ForEach(HighlightColor.allCases) { mark in
                        Text(mark.name).tag(EntryColor.highlight(mark))
                    }
                }
                .labelsHidden()
                .fixedSize()
                Text("\(visible.count) / \(notes.count)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DeckColor.muted)
                    .padding(.leading, 7)
                    .accessibilityLabel(L10n.text("Показано %@ из %@", String(describing: visible.count), String(describing: notes.count)))
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 12)

            Rectangle().fill(DeckColor.rule).frame(height: 1)
            if visible.isEmpty {
                Text(notes.isEmpty ? L10n.text("Здесь появятся твои цитаты и заметки.") : L10n.text("По этим фильтрам ничего нет."))
                    .foregroundStyle(DeckColor.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { note in
                            entry(note)
                            Rectangle().fill(DeckColor.rule).frame(height: 1)
                        }
                    }
                    .padding(.horizontal, 22)
                }
            }
        }
        .frame(width: 650, height: 515)
        .foregroundStyle(DeckColor.type)
        .background(DeckColor.panel)
    }

    private func entry(_ note: ReaderNote) -> some View {
        Button { open(note) } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(book.label(for: note.position))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DeckColor.muted)
                        .lineLimit(1)
                    if !note.quote.isEmpty {
                        Text("«\(note.quote)»")
                            .font(.system(size: 17, design: .serif))
                            .lineSpacing(3)
                    }
                    if !note.text.isEmpty {
                        Text(note.text)
                            .font(.system(size: 14))
                            .foregroundStyle(note.quote.isEmpty ? DeckColor.type : DeckColor.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("↗")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(DeckColor.muted)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 15)
            .padding(.leading, 14)
            .overlay(alignment: .leading) {
                Rectangle().fill(note.highlight?.swatch ?? DeckColor.rule)
                    .frame(width: 3)
                    .padding(.vertical, 15)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(note.highlight.map { L10n.text("Цвет: %@. Перейти к фрагменту.", String(describing: $0.name)) } ?? L10n.text("Перейти к фрагменту."))
    }
}
