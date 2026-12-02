import AppKit
import SwiftUI

struct QuickSearchView: View {
    let books: [Book]
    var open: (LibrarySearch.Hit.ID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var index: LibrarySearch?
    @State private var hits: [LibrarySearch.Hit] = []
    @State private var selected = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(">").foregroundStyle(DeckColor.muted).accessibilityHidden(true)
                SearchInput(text: $query, move: move, submit: submit, cancel: { dismiss() })
                    .frame(height: 27)
                    .accessibilityLabel(L10n.text("Поиск по книгам, заметкам и цитатам"))
                Text("⌘K").foregroundStyle(DeckColor.muted).accessibilityHidden(true)
            }
            .font(.system(size: 13, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 15)
            .padding(.vertical, 11)
            Rectangle().fill(DeckColor.rule).frame(height: 1)

            if hits.isEmpty {
                Text(index == nil ? L10n.text("Готовлю поиск…") :
                     books.isEmpty ? L10n.text("На полке пока нет книг.") : L10n.text("Ничего не найдено."))
                    .foregroundStyle(DeckColor.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(Array(hits.enumerated()), id: \.element.id) { row, hit in
                                Button { open(hit.id) } label: { result(hit, isSelected: row == selected) }
                                    .buttonStyle(.plain)
                                    .id(hit.id)
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: activeHit?.id) { _, id in if let id { scroll.scrollTo(id) } }
                }
            }

            HStack {
                Text(L10n.text("↑↓ выбрать   ↵ открыть"))
                Spacer()
                Button(L10n.text("Esc закрыть")) { dismiss() }.buttonStyle(.plain)
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(DeckColor.muted)
            .padding(12)
            .overlay(alignment: .top) { Rectangle().fill(DeckColor.rule).frame(height: 1) }
        }
        .frame(width: 560, height: 370)
        .foregroundStyle(DeckColor.type)
        .background(DeckColor.ink)
        .task(id: books) {
            let library = await Task.detached(priority: .userInitiated) { LibrarySearch(books: books) }.value
            guard !Task.isCancelled else { return }
            index = library
            updateResults()
        }
        .onChange(of: query) { _, _ in updateResults() }
    }

    private var activeHit: LibrarySearch.Hit? { hits.indices.contains(selected) ? hits[selected] : nil }

    private func result(_ hit: LibrarySearch.Hit, isSelected: Bool) -> some View {
        HStack(spacing: 9) {
            Text(hit.id.note == nil ? "[B]" : "[N]")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(hit.highlight?.swatch ?? DeckColor.muted)
                .accessibilityLabel(hit.id.note == nil ? L10n.text("Книга") : L10n.text("Заметка"))
            VStack(alignment: .leading, spacing: 3) {
                Text(hit.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if !hit.context.isEmpty {
                    Text(hit.context).font(.system(size: 11)).foregroundStyle(DeckColor.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(hit.location).font(.system(size: 10, design: .monospaced))
                .foregroundStyle(DeckColor.muted).lineLimit(1).frame(maxWidth: 105, alignment: .trailing)
        }
        .padding(8)
        .background(isSelected ? DeckColor.panel : DeckColor.ink)
        .overlay(alignment: .leading) {
            Rectangle().fill(isSelected ? DeckColor.type : .clear).frame(width: 2)
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func updateResults() {
        hits = index?.results(for: query) ?? []
        selected = 0
    }

    private func move(_ step: Int) {
        guard !hits.isEmpty else { return }
        selected = (selected + step + hits.count) % hits.count
    }

    private func submit() {
        if let activeHit { open(activeHit.id) }
    }
}

struct SearchInput: NSViewRepresentable {
    @Binding var text: String
    var move: (Int) -> Void
    var submit: () -> Void
    var cancel: () -> Void
    var placeholder = L10n.text("Книга, заметка или цитата")
    var label = L10n.text("Поиск по библиотеке")

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let input = Field()
        input.delegate = context.coordinator
        input.isEditable = true
        input.isSelectable = true
        input.usesSingleLineMode = true
        input.isBordered = false
        input.drawsBackground = false
        input.focusRingType = .none
        input.font = .monospacedSystemFont(ofSize: 14, weight: .medium)
        input.textColor = NSColor(DeckColor.type)
        input.placeholderString = placeholder
        input.setAccessibilityLabel(label)
        return input
    }

    func updateNSView(_ view: NSTextField, context: Context) {
        context.coordinator.parent = self
        if view.stringValue != text { view.stringValue = text }
    }

    private final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                window?.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchInput

        init(_ parent: SearchInput) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            if let input = notification.object as? NSTextField { parent.text = input.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.moveUp(_:)): parent.move(-1)
            case #selector(NSResponder.moveDown(_:)): parent.move(1)
            case #selector(NSResponder.insertNewline(_:)): parent.submit()
            case #selector(NSResponder.cancelOperation(_:)): parent.cancel()
            default: return false
            }
            return true
        }
    }
}
